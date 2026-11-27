import { Module } from '@nestjs/common';
import { BranchesController, BranchesService } from './branches.js';
import { TenantsController, TenantsService } from './tenants.js';
import { UsersController, UsersService } from './users.js';

/** Clients (tenants), their branches and their users. */
@Module({
  controllers: [TenantsController, BranchesController, UsersController],
  providers: [TenantsService, BranchesService, UsersService],
})
export class OrganisationModule {}
