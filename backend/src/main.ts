import { NestFactory } from '@nestjs/core';
import { AppModule } from './app.module';
import { ValidationPipe, Logger } from '@nestjs/common';
import { AllExceptionsFilter } from './common/all-exceptions.filter';

async function bootstrap() {
  const logger = new Logger('Bootstrap');
  // rawBody: true — Nest additionally captures the exact raw request bytes
  // (req.rawBody) alongside the normal parsed req.body, for every request.
  // Only the Razorpay webhook handler uses it (RazorpayWebhookController),
  // to verify Razorpay's signature against the exact bytes it signed —
  // verifying against a re-serialized JSON.stringify(req.body) can differ
  // byte-for-byte (key order, whitespace) and silently fail signature
  // checks that should have passed. Every other route is unaffected.
  const app = await NestFactory.create(AppModule, { rawBody: true });

  app.enableCors({
    origin: '*',
    methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'],
    allowedHeaders: [
      'Content-Type',
      'Authorization',
      'x-admin-secret',
      'X-Admin-Secret',
    ],
  });

  app.useGlobalPipes(
    new ValidationPipe({
      whitelist: true,
      transform: true,
    }),
  );

  app.useGlobalFilters(new AllExceptionsFilter());

  const port = process.env.PORT || 3000;
  await app.listen(port, '0.0.0.0');
  const role = (process.env.WORKLOAD_ROLE || 'all').toLowerCase();
  logger.log(
    `K-CHAT NestJS Backend running on port ${port} (0.0.0.0) — WORKLOAD_ROLE=${role}`,
  );
  if (role === 'core') {
    logger.log(
      'Core API mode: Catalog, Billing, Users, Admin, Comments, Auth. Chat/Challenge/LLM traffic not served by this process.',
    );
  } else if (role === 'chat') {
    logger.log(
      'Chat API mode: Orchestrator, Chat (WebSocket), Challenge. Catalog/Billing/Users/Admin/Comments traffic not served by this process.',
    );
  }
}

// Bootstrap errors (bad DB config, a real DI cycle, port already in use,
// etc.) used to just crash with a raw unhandled-rejection dump. Now they're
// caught, logged clearly with an explicit exit, so a boot failure is always
// unambiguous in the logs instead of an opaque stack trace scrolling past.
bootstrap().catch((err) => {
  const logger = new Logger('Bootstrap');
  logger.error(
    `Fatal error during startup — the server did not start: ${err?.message || err}`,
  );
  if (err?.stack) logger.error(err.stack);
  process.exit(1);
});
