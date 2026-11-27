import { Global, Module } from '@nestjs/common';
import { AuthController } from './auth.controller.js';
import { AuthService } from './auth.service.js';
import { RolesController } from './roles.controller.js';

@Global()
@Module({
  controllers: [AuthController, RolesController],
  providers: [AuthService],
  exports: [AuthService],
})
export class AuthModule {}
