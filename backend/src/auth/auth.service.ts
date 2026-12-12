import {
  Injectable,
  UnauthorizedException,
  ConflictException,
  BadRequestException,
} from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { JwtService } from '@nestjs/jwt';
import * as bcrypt from 'bcrypt';
import { UserEntity } from '../database/entities/user.entity';
import { RefreshTokenEntity } from '../database/entities/refresh-token.entity';
import { SignupDto } from './dto/signup.dto';
import { LoginDto } from './dto/login.dto';
import { FirebaseLoginDto } from './dto/firebase-login.dto';
import { getAuth, DecodedIdToken } from 'firebase-admin/auth';

@Injectable()
export class AuthService {
  constructor(
    @InjectRepository(UserEntity)
    private readonly userRepository: Repository<UserEntity>,
    @InjectRepository(RefreshTokenEntity)
    private readonly refreshTokenRepository: Repository<RefreshTokenEntity>,
    private readonly jwtService: JwtService,
  ) {}

  async signup(dto: SignupDto) {
    // The 2-step onboarding flow no longer asks the user to pick a username
    // — it's derived from their name and made unique automatically. An
    // explicit username is still honored if an older client sends one (and
    // still checked for a conflict), purely for backward compatibility.
    const username = dto.username
      ? dto.username
      : await this.generateUniqueUsername(dto.display_name);

    const existing = await this.userRepository.findOne({ where: { username } });
    if (existing) {
      throw new ConflictException('Username already taken');
    }

    const salt = await bcrypt.genSalt(10);
    const password_hash = await bcrypt.hash(dto.password, salt);

    const user = this.userRepository.create({
      username,
      password_hash,
      email: dto.email,
      display_name: dto.display_name || username,
      age: dto.age,
      gender: dto.gender,
      coin_balance: 100, // Initial free coin balance
    });

    const savedUser = await this.userRepository.save(user);
    const tokens = await this.generateTokens(savedUser);
    return {
      user: this.sanitizeUser(savedUser),
      ...tokens,
    };
  }

  // Slugifies the given display name into a base username (lowercase,
  // alphanumeric, underscores for spaces/punctuation, clamped to a sane
  // length), then appends a numeric suffix — starting from a small random
  // offset so two people named "Rahul" signing up around the same moment
  // don't both land on "rahul1" and race each other — until a free one is
  // found. Falls back to a generic "player" base if the name has no usable
  // characters at all (e.g. purely emoji/symbols).
  private async generateUniqueUsername(displayName: string): Promise<string> {
    const base =
      (displayName || '')
        .toLowerCase()
        .trim()
        .replace(/[^a-z0-9]+/g, '_')
        .replace(/^_+|_+$/g, '')
        .slice(0, 20) || 'player';

    // Try the bare slug first — reads cleanest when it's actually free.
    if (!(await this.userRepository.findOne({ where: { username: base } }))) {
      return base;
    }

    let attempt = Math.floor(Math.random() * 20) + 1;
    for (let i = 0; i < 50; i++) {
      const candidate = `${base}${attempt}`;
      if (
        !(await this.userRepository.findOne({ where: { username: candidate } }))
      ) {
        return candidate;
      }
      attempt++;
    }

    // Extremely unlikely fallback — guarantees uniqueness outright.
    return `${base}_${Date.now().toString(36)}`;
  }

  async login(dto: LoginDto) {
    const user = await this.userRepository.findOne({
      where: { username: dto.username },
    });
    if (!user) {
      throw new UnauthorizedException('Invalid username or password');
    }

    if (!user.password_hash) {
      throw new UnauthorizedException('Invalid username or password');
    }

    const isPasswordValid = await bcrypt.compare(
      dto.password,
      user.password_hash,
    );
    if (!isPasswordValid) {
      throw new UnauthorizedException('Invalid username or password');
    }

    user.last_active = new Date();
    await this.userRepository.save(user);

    const tokens = await this.generateTokens(user);
    return {
      user: this.sanitizeUser(user),
      ...tokens,
    };
  }

  async firebaseLogin(dto: FirebaseLoginDto) {
    let decodedToken: DecodedIdToken;
    try {
      decodedToken = await getAuth().verifyIdToken(dto.id_token);
    } catch (e) {
      throw new UnauthorizedException('Invalid Firebase ID token');
    }

    const phone = decodedToken.phone_number;
    if (!phone) {
      throw new UnauthorizedException(
        'Firebase token does not contain a verified phone number',
      );
    }

    // Look up the user by phone number
    let user = await this.userRepository.findOne({ where: { phone } });
    let isNewUser = false;

    if (!user) {
      isNewUser = true;
      // Signup: create a new user entity
      // Use the provided display name, or fall back to "Player" + portion of phone number
      const displayName = dto.display_name?.trim() || `User_${phone.slice(-4)}`;
      const username = await this.generateUniqueUsername(displayName);

      user = this.userRepository.create({
        username,
        phone,
        display_name: displayName,
        coin_balance: 100, // Initial free coins
      });

      user = await this.userRepository.save(user);
    } else if (
      !user.age ||
      !user.gender ||
      !user.display_name
    ) {
      isNewUser = true;
    }

    user.last_active = new Date();
    await this.userRepository.save(user);

    const tokens = await this.generateTokens(user);

    return {
      user: this.sanitizeUser(user),
      is_new_user: isNewUser,
      ...tokens,
    };
  }

  // Accepts an Indian mobile number in any common shape and returns it in
  // E.164 ("+91XXXXXXXXXX") — the same format Firebase phone auth stored,
  // so users created before this login existed are found by the same key.
  private normalizePhone(raw: string): string {
    let digits = (raw || '').replace(/\D/g, '');
    if (digits.length === 12 && digits.startsWith('91')) {
      digits = digits.slice(2);
    } else if (digits.length === 11 && digits.startsWith('0')) {
      digits = digits.slice(1);
    }
    if (!/^[6-9]\d{9}$/.test(digits)) {
      throw new BadRequestException(
        'Please enter a valid 10-digit mobile number',
      );
    }
    return `+91${digits}`;
  }

  async phoneLogin(rawPhone: string) {
    const phone = this.normalizePhone(rawPhone);

    let user = await this.userRepository.findOne({ where: { phone } });

    if (!user) {
      const displayName = `User_${phone.slice(-4)}`;
      const username = await this.generateUniqueUsername(displayName);
      user = await this.userRepository.save(
        this.userRepository.create({
          username,
          phone,
          display_name: displayName,
          coin_balance: 100,
        }),
      );
    }

    if (user.status === 'suspended') {
      throw new UnauthorizedException('This account has been suspended');
    }

    // Onboarding is needed until name, age and gender are all filled in —
    // also covers someone who closed the app mid-onboarding last time.
    const isNewUser =
      !user.age ||
      !user.gender ||
      !user.display_name ||
      /^User_\d{4}$/.test(user.display_name);

    user.last_active = new Date();
    await this.userRepository.save(user);

    const tokens = await this.generateTokens(user);
    return {
      user: this.sanitizeUser(user),
      is_new_user: isNewUser,
      ...tokens,
    };
  }

  async refresh(refreshToken: string) {
    let payload: any;
    try {
      payload = this.jwtService.verify(refreshToken, {
        secret: process.env.JWT_REFRESH_SECRET || 'kchat_refresh_secret_456',
      });
    } catch {
      throw new UnauthorizedException('Invalid or expired refresh token');
    }

    const user = await this.userRepository.findOne({
      where: { id: payload.sub },
    });
    if (!user) {
      throw new UnauthorizedException('User not found');
    }

    // Check hashed refresh token in database
    const tokenRecord = await this.refreshTokenRepository.findOne({
      where: { user_id: user.id, revoked: false },
      order: { created_at: 'DESC' },
    });

    if (!tokenRecord || new Date() > tokenRecord.expires_at) {
      throw new UnauthorizedException('Refresh token revoked or expired');
    }

    // Generate new tokens (token rotation)
    tokenRecord.revoked = true;
    await this.refreshTokenRepository.save(tokenRecord);

    const newTokens = await this.generateTokens(user);
    return {
      user: this.sanitizeUser(user),
      ...newTokens,
    };
  }

  async logout(userId: string) {
    await this.refreshTokenRepository.update(
      { user_id: userId },
      { revoked: true },
    );
    return { message: 'Logged out successfully' };
  }

  private async generateTokens(user: UserEntity) {
    const payload = { sub: user.id, username: user.username };

    const access_token = this.jwtService.sign(payload, {
      secret: process.env.JWT_ACCESS_SECRET || 'kchat_secret_key_123',
      expiresIn: '30d',
    });

    const refresh_token = this.jwtService.sign(payload, {
      secret: process.env.JWT_REFRESH_SECRET || 'kchat_refresh_secret_456',
      expiresIn: '90d',
    });

    const salt = await bcrypt.genSalt(10);
    const token_hash = await bcrypt.hash(refresh_token, salt);
    const expires_at = new Date(Date.now() + 90 * 24 * 60 * 60 * 1000);

    await this.refreshTokenRepository.save(
      this.refreshTokenRepository.create({
        user_id: user.id,
        token_hash,
        expires_at,
        revoked: false,
      }),
    );

    return { access_token, refresh_token };
  }

  private sanitizeUser(user: UserEntity) {
    const { password_hash, ...sanitized } = user;
    return sanitized;
  }
}
