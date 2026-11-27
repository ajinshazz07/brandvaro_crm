import { Body, Controller, Get, HttpCode, Param, ParseUUIDPipe, Patch, Post, Query } from '@nestjs/common';
import { type AuthUser, CurrentUser, Roles } from '../auth/decorators.js';
import { AssignLeadDto, CreateLeadDto, LeadListQuery, OutcomeDto, ReopenDto, SummaryQuery, UpdateLeadDto } from './dto.js';
import { LeadsService } from './leads.service.js';

const MANAGERS = ['SUPER_ADMIN', 'CLIENT_ADMIN', 'MANAGER'] as const;

/** Open to every role; LeadsService limits what each can see and do. */
@Controller('leads')
export class LeadsController {
  constructor(private readonly leads: LeadsService) {}

  @Get()
  list(@CurrentUser() user: AuthUser, @Query() query: LeadListQuery) {
    return this.leads.list(user, query);
  }

  @Get('summary')
  async summary(@CurrentUser() user: AuthUser, @Query() query: SummaryQuery) {
    return { counts: await this.leads.summary(user, query.tenantId) };
  }

  @Get(':id')
  async get(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    return { lead: await this.leads.get(user, id) };
  }

  @Post()
  create(@CurrentUser() user: AuthUser, @Body() dto: CreateLeadDto) {
    return this.leads.create(user, dto);
  }

  @Patch(':id')
  async update(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: UpdateLeadDto) {
    return { lead: await this.leads.update(user, id, dto) };
  }

  @Roles(...MANAGERS)
  @Post(':id/assign')
  @HttpCode(200)
  async assign(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: AssignLeadDto) {
    return { lead: await this.leads.assign(user, id, dto) };
  }

  @Roles('TELECALLER')
  @Post(':id/claim')
  @HttpCode(200)
  async claim(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    return { lead: await this.leads.claim(user, id) };
  }

  @Post(':id/outcome')
  @HttpCode(200)
  async outcome(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: OutcomeDto) {
    return { lead: await this.leads.outcome(user, id, dto) };
  }

  @Roles(...MANAGERS)
  @Post(':id/reopen')
  @HttpCode(200)
  async reopen(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: ReopenDto) {
    return { lead: await this.leads.reopen(user, id, dto) };
  }
}
