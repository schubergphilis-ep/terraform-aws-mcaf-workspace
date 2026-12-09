################################################################################
# Workspace
################################################################################

module "tfe-workspace" {
  source  = "schubergphilis-ep/mcaf-workspace/tfe"
  version = "~> 3.2.0"

  name                                         = var.name
  agent_pool_id                                = var.execution_mode == "agent" ? var.agent_pool_id : null
  allow_destroy_plan                           = var.allow_destroy_plan
  assessments_enabled                          = var.assessments_enabled
  auto_apply                                   = var.auto_apply
  auto_apply_run_trigger                       = var.auto_apply_run_trigger
  auto_destroy_activity_duration               = var.auto_destroy_activity_duration
  auto_destroy_at                              = var.auto_destroy_at
  branch                                       = var.branch
  clear_text_env_variables                     = var.region != null ? merge(var.clear_text_env_variables, { AWS_DEFAULT_REGION = var.region }) : var.clear_text_env_variables
  clear_text_hcl_variables                     = var.clear_text_hcl_variables
  clear_text_terraform_variables               = var.clear_text_terraform_variables
  description                                  = var.description
  execution_mode                               = var.execution_mode
  file_triggers_enabled                        = var.file_triggers_enabled
  force_delete                                 = var.force_delete
  github_app_installation_id                   = var.repository_identifier != null ? var.github_app_installation_id : null
  global_remote_state                          = var.global_remote_state
  notification_configuration                   = var.notification_configuration
  oauth_token_id                               = var.repository_identifier != null ? var.oauth_token_id : null
  project_id                                   = var.project_id
  queue_all_runs                               = var.queue_all_runs
  remote_state_consumer_ids                    = var.remote_state_consumer_ids
  repository_identifier                        = var.repository_identifier
  sensitive_env_variables                      = var.sensitive_env_variables
  sensitive_hcl_variables                      = var.sensitive_hcl_variables
  sensitive_terraform_variables                = var.sensitive_terraform_variables
  speculative_enabled                          = var.speculative_enabled
  ssh_key_id                                   = var.ssh_key_id
  terraform_organization                       = var.terraform_organization
  terraform_version                            = var.terraform_version
  trigger_patterns                             = var.trigger_patterns
  trigger_patterns_working_directory_recursive = var.trigger_patterns_working_directory_recursive
  variable_set_ids                             = var.variable_set_ids
  variable_set_names                           = var.variable_set_names
  working_directory                            = var.working_directory
  working_directory_without_vcs                = var.working_directory_without_vcs
  workspace_tags                               = var.workspace_tags
}

################################################################################
# RBAC
################################################################################

// Not a lookup per team: its for_each keys would depend on `team_id`, which is unknown at plan for a team created in the same run.
data "tfe_teams" "default" {
  count = length(var.team_access) > 0 ? 1 : 0

  organization = var.terraform_organization
}

resource "tfe_team_access" "default" {
  for_each = var.team_access

  access       = each.value.access
  team_id      = each.value.team_id != null ? each.value.team_id : lookup(data.tfe_teams.default[0].ids, each.key, null)
  workspace_id = module.tfe-workspace.workspace_id

  dynamic "permissions" {
    for_each = each.value.permissions != null ? { create = true } : {}

    content {
      run_tasks         = each.value.permissions["run_tasks"]
      runs              = each.value.permissions["runs"]
      sentinel_mocks    = each.value.permissions["sentinel_mocks"]
      state_versions    = each.value.permissions["state_versions"]
      variables         = each.value.permissions["variables"]
      workspace_locking = each.value.permissions["workspace_locking"]
    }
  }

  lifecycle {
    precondition {
      condition     = each.value.team_id != null || contains(keys(data.tfe_teams.default[0].ids), each.key)
      error_message = "Team \"${each.key}\" was not found in the organization. Set team_access[\"${each.key}\"].team_id when the team is created in the same run."
    }
  }
}

################################################################################
# Authentication TFE Workspace <> AWS IAM Role
################################################################################

module "auth" {
  count = var.authentication != null && var.authentication.enabled ? 1 : 0

  source = "./modules/auth"

  set_terraform_role_arn_variables = var.authentication.role_settings.set_terraform_role_arn_variables
  tags                             = var.tags
  terraform_organization           = var.terraform_organization
  workspace_id                     = module.tfe-workspace.workspace_id

  oidc_settings = {
    audience       = var.authentication.oidc_settings.audience
    project_name   = var.authentication.oidc_settings.project_name
    project_scope  = var.authentication.oidc_settings.project_scope
    provider_arn   = var.authentication.oidc_settings.provider_arn
    site_address   = var.authentication.oidc_settings.site_address
    workspace_name = var.name
  }

  role_settings = {
    apply                    = var.authentication.role_settings.apply
    name                     = coalesce(var.authentication.role_settings.name, "TFEPipeline${replace(title(var.name), "/[_-]/", "")}")
    path                     = var.authentication.role_settings.path
    permissions_boundary_arn = var.authentication.role_settings.permissions_boundary_arn
    plan                     = var.authentication.role_settings.plan
    postfix                  = var.authentication.role_settings.postfix
    run                      = var.authentication.role_settings.run
  }
}
