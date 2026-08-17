import {
  IsString,
  IsNotEmpty,
  MinLength,
  MaxLength,
  IsOptional,
  IsEmail,
  IsInt,
  Min,
  Max,
  IsIn,
} from 'class-validator';
import { Type } from 'class-transformer';

export class SignupDto {
  // Username is now SYSTEM-GENERATED (unique, derived from display_name) as
  // part of the simplified 2-step onboarding flow — the field is still
  // accepted here (and still validated when present) purely for backward
  // compatibility with any older client, but the mobile app no longer asks
  // the user to choose one.
  @IsOptional()
  @IsString()
  @MinLength(3)
  @MaxLength(32)
  username?: string;

  @IsString()
  @IsNotEmpty()
  @MinLength(6)
  password: string;

  @IsOptional()
  @IsEmail()
  email?: string;

  // Step 1 of onboarding: the user's name. Required — it's both what's
  // displayed in the app AND the seed for the auto-generated username.
  @IsString()
  @IsNotEmpty()
  @MinLength(1)
  @MaxLength(64)
  display_name: string;

  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(13)
  @Max(120)
  age?: number;

  // Step 2 of onboarding offers only Male/Female — 'other' is still accepted
  // here so any pre-existing account/data with that value keeps validating,
  // but the signup UI itself only presents the two options.
  @IsOptional()
  @IsString()
  @IsIn(['male', 'female', 'other'])
  gender?: string;
}
