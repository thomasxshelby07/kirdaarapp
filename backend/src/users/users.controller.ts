import {
  Controller,
  Get,
  Put,
  Post,
  Delete,
  Body,
  UseGuards,
  Req,
} from '@nestjs/common';
import { AuthGuard } from '@nestjs/passport';
import { UsersService } from './users.service';
import { IsInt, IsOptional, IsString, Max, Min } from 'class-validator';

export class UpdateProfileDto {
  @IsString()
  @IsOptional()
  display_name?: string;

  @IsInt()
  @IsOptional()
  @Min(1)
  @Max(120)
  age?: number;

  @IsString()
  @IsOptional()
  gender?: string;

  @IsInt()
  @IsOptional()
  @Min(0)
  @Max(100)
  avatar_index?: number;
}

@Controller('users')
@UseGuards(AuthGuard('jwt'))
export class UsersController {
  constructor(private readonly usersService: UsersService) {}

  @Get('me')
  async getProfile(@Req() req: any) {
    const { password_hash, ...user } = req.user;
    return user;
  }

  @Put('me')
  async updateProfile(@Req() req: any, @Body() body: UpdateProfileDto) {
    return this.usersService.updateProfile(req.user.id, body);
  }

  @Delete('me')
  async deleteAccount(@Req() req: any) {
    await this.usersService.deleteAccount(req.user.id);
    return { message: 'Account deleted' };
  }

  // "Erase Data" — separate, narrower action from Delete Account above.
  // Clears the user's Story/Challenge chat history only; the account
  // itself, coin balance, and purchase history are untouched (see
  // UsersService.eraseData for exactly why).
  @Delete('me/data')
  async eraseData(@Req() req: any) {
    const result = await this.usersService.eraseData(req.user.id);
    return { message: 'Chat data erased', ...result };
  }

  @Get('me/daily-bonus')
  async getDailyBonusStatus(@Req() req: any) {
    return this.usersService.getDailyBonusStatus(req.user.id);
  }

  @Post('me/daily-bonus/claim')
  async claimDailyBonus(@Req() req: any) {
    return this.usersService.claimDailyBonus(req.user.id);
  }
}
