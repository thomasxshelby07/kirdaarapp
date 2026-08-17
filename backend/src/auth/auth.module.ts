import { Module, OnModuleInit } from '@nestjs/common';
import { TypeOrmModule } from '@nestjs/typeorm';
import { JwtModule } from '@nestjs/jwt';
import { PassportModule } from '@nestjs/passport';
import { UserEntity } from '../database/entities/user.entity';
import { RefreshTokenEntity } from '../database/entities/refresh-token.entity';
import { AuthService } from './auth.service';
import { AuthController } from './auth.controller';
import { JwtStrategy } from './jwt.strategy';
import { RedisModule } from '../redis/redis.module';
import { RateLimitGuard } from '../common/rate-limit.guard';
import { initializeApp, getApps, cert } from 'firebase-admin/app';
import * as path from 'path';
import * as fs from 'fs';

@Module({
  imports: [
    TypeOrmModule.forFeature([UserEntity, RefreshTokenEntity]),
    PassportModule,
    JwtModule.register({}),
    RedisModule,
  ],
  controllers: [AuthController],
  providers: [AuthService, JwtStrategy, RateLimitGuard],
  exports: [AuthService, JwtStrategy, PassportModule],
})
export class AuthModule implements OnModuleInit {
  onModuleInit() {
    if (getApps().length > 0) return;

    try {
      const projectId = process.env.FIREBASE_PROJECT_ID;
      const privateKey = process.env.FIREBASE_PRIVATE_KEY;
      const clientEmail = process.env.FIREBASE_CLIENT_EMAIL;

      if (projectId && privateKey && clientEmail) {
        initializeApp({
          credential: cert({
            projectId,
            privateKey: (() => {
              let key = privateKey.replace(/\\n/g, '\n');
              if (key.startsWith('"') && key.endsWith('"')) {
                key = key.slice(1, -1);
              }
              if (key.startsWith("'") && key.endsWith("'")) {
                key = key.slice(1, -1);
              }
              return key;
            })(),
            clientEmail,
          }),
        });
        console.log(
          'Firebase Admin SDK initialized successfully from env variables',
        );
        return;
      }

      const candidates = [
        path.resolve(__dirname, '../../../firebase-service-account.json'),
        path.resolve(process.cwd(), 'firebase-service-account.json'),
        path.resolve(__dirname, '../../firebase-service-account.json'),
      ];

      let serviceAccountPath = '';
      for (const p of candidates) {
        if (fs.existsSync(p)) {
          serviceAccountPath = p;
          break;
        }
      }

      if (serviceAccountPath) {
        initializeApp({
          credential: cert(serviceAccountPath),
        });
        console.log('Firebase Admin SDK initialized successfully from file');
      } else {
        console.warn(
          'Firebase Admin SDK: No environment variables or credential file found.',
        );
      }
    } catch (e) {
      console.error('Failed to initialize Firebase Admin SDK:', e);
    }
  }
}
