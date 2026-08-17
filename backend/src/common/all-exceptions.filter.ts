import {
  ArgumentsHost,
  Catch,
  ExceptionFilter,
  HttpException,
  HttpStatus,
  Logger,
} from '@nestjs/common';
import { Request, Response } from 'express';

/**
 * Global safety net for the "no raw error ever reaches the user" brief,
 * backend side. Nest's own default behavior already keeps unhandled
 * exceptions from leaking (an uncaught non-HttpException already becomes a
 * generic 500 "Internal server error"), but this filter makes that
 * explicit and consistent rather than relying on the framework default:
 *
 * - A deliberately thrown HttpException (BadRequestException('Invalid
 *   credentials'), NotFoundException('Story not found'), etc.) — the kind
 *   every controller/service in this app already throws for expected,
 *   user-facing failures — passes its status and message through
 *   unchanged. Those messages were written to be shown to a user.
 * - Anything else (a raw TypeORM QueryFailedError, a null pointer, an
 *   unexpected exception from ioredis, whatever) is logged here with its
 *   full stack trace via Nest's Logger (server console only) and the
 *   client only ever gets back a generic
 *   {"statusCode":500,"message":"Something went wrong. Please try again."}
 *   — never the real error text, class name, or stack.
 */
@Catch()
export class AllExceptionsFilter implements ExceptionFilter {
  private readonly logger = new Logger('UnhandledException');

  catch(exception: unknown, host: ArgumentsHost) {
    const ctx = host.switchToHttp();
    const response = ctx.getResponse<Response>();
    const request = ctx.getRequest<Request>();

    if (exception instanceof HttpException) {
      const status = exception.getStatus();
      response.status(status).json(exception.getResponse());
      return;
    }

    const err = exception as any;
    this.logger.error(
      `${request?.method} ${request?.url} — ${err?.message || err}`,
      err?.stack,
    );

    response.status(HttpStatus.INTERNAL_SERVER_ERROR).json({
      statusCode: HttpStatus.INTERNAL_SERVER_ERROR,
      message: 'Something went wrong. Please try again.',
    });
  }
}
