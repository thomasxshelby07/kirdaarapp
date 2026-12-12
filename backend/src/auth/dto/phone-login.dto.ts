import { IsString, IsNotEmpty, MaxLength } from 'class-validator';

// Phone-number-only login (no OTP). The number is normalized server-side
// (see AuthService.normalizePhone) so "9876543210", "+91 98765 43210" and
// "919876543210" all map to the same account — including accounts created
// earlier through Firebase phone auth, which stored E.164 ("+919876543210").
export class PhoneLoginDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(20)
  phone: string;
}
