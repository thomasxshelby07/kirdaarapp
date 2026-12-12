import { Controller, Post, Body, UseGuards, Req } from '@nestjs/common';
import { AuthService } from './auth.service';
import { SignupDto } from './dto/signup.dto';
import { LoginDto } from './dto/login.dto';
import { RefreshDto } from './dto/refresh.dto';
import { FirebaseLoginDto } from './dto/firebase-login.dto';
import { PhoneLoginDto } from './dto/phone-login.dto';
import { AuthGuard } from '@nestjs/passport';
import { RateLimitGuard, RateLimit } from '../common/rate-limit.guard';

@Controller('auth')
export class AuthController {
  constructor(private readonly authService: AuthService) {}

  // Rate-limited: these three are the classic brute-force / credential-
  // stuffing / token-guessing targets, and (signup, login) run before any
  // auth exists to identify the caller other than IP. Limits are generous
  // enough not to bother a real user who mistypes a password a few times,
  // tight enough to blunt an automated hammering loop.
  @UseGuards(RateLimitGuard)
  @RateLimit(8, 60)
  @Post('signup')
  async signup(@Body() dto: SignupDto) {
    return this.authService.signup(dto);
  }

  @UseGuards(RateLimitGuard)
  @RateLimit(10, 60)
  @Post('login')
  async login(@Body() dto: LoginDto) {
    return this.authService.login(dto);
  }

  @UseGuards(RateLimitGuard)
  @RateLimit(20, 60)
  @Post('refresh')
  async refresh(@Body() dto: RefreshDto) {
    return this.authService.refresh(dto.refresh_token);
  }

  // Phone-number login without OTP: creates the account on first use and
  // returns is_new_user so the app shows onboarding (name/age/gender).
  @UseGuards(RateLimitGuard)
  @RateLimit(10, 60)
  @Post('phone-login')
  async phoneLogin(@Body() dto: PhoneLoginDto) {
    return this.authService.phoneLogin(dto.phone);
  }

  // Kept only so app builds that still use Firebase OTP keep working.
  @UseGuards(RateLimitGuard)
  @RateLimit(15, 60)
  @Post('firebase-login')
  async firebaseLogin(@Body() dto: FirebaseLoginDto) {
    return this.authService.firebaseLogin(dto);
  }

  @UseGuards(AuthGuard('jwt'))
  @Post('logout')
  async logout(@Req() req: any) {
    return this.authService.logout(req.user.id);
  }
}
