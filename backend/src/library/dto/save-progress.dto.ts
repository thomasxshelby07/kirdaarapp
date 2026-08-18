import { IsInt, IsNumber, Min, Max } from 'class-validator';

export class SaveProgressDto {
  @IsInt()
  @Min(1)
  chapter_number: number;

  @IsNumber()
  @Min(0.0)
  @Max(100.0)
  scroll_position: number;
}
