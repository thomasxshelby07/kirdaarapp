import {
  IsString,
  IsNotEmpty,
  IsOptional,
  MaxLength,
  MinLength,
} from 'class-validator';

export class FirebaseLoginDto {
  @IsString()
  @IsNotEmpty()
  id_token: string;

  @IsOptional()
  @IsString()
  @MinLength(1)
  @MaxLength(64)
  display_name?: string;
}
