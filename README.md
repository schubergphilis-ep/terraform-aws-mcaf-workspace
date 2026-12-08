# terraform-aws-mcaf-workspace

This module uses the terraform-tfe-mcaf-workspace module to create a Terraform Cloud workspace and extends the features to manage AWS resources. This is done by creating an IAM role and configuring the workspace to authenticate with AWS using OIDC workload identity.

## Usage

### Authentication

The module creates one or more IAM roles that Terraform Cloud assumes using OIDC workload identity, configured via the `authentication` object. Benefits of using OIDC:

- No long-lived credentials are stored or managed
- Native integration with Terraform Cloud workload identity
- Automatic temporary credential issuance for each run

Trust settings live under `authentication.oidc_settings`; the IAM roles live under `authentication.role_settings`. Roles are defined per run phase and are each optional:

- `role_settings.run` — assumed for any phase without a dedicated role. Backs `TFC_AWS_RUN_ROLE_ARN` and acts as the fallback.
- `role_settings.plan` — assumed during the plan phase. Backs `TFC_AWS_PLAN_ROLE_ARN`.
- `role_settings.apply` — assumed during the apply phase. Backs `TFC_AWS_APPLY_ROLE_ARN`.

Terraform Cloud resolves the role for each phase in order: the phase-specific ARN (`TFC_AWS_PLAN_ROLE_ARN` for plan, `TFC_AWS_APPLY_ROLE_ARN` for apply) when set, otherwise `TFC_AWS_RUN_ROLE_ARN`.
So `run` is the catch-all role and `plan`/`apply` are optional overrides: keep `run` set so every phase always resolves to a role, or omit it when `plan` and `apply` already cover every phase you run.
`role_settings.name` is the shared base name that the plan and apply roles append `Plan`/`Apply` to.
`plan` and `apply` must be set together (both or neither), and at least one of `run`/`plan`/`apply` must be set.

#### Role ARN Terraform variables

By default the role ARNs are set only as environment variables (which dynamic credentials require). 
Set `role_settings.set_terraform_role_arn_variables = true` to *also* expose each role ARN as a Terraform-category workspace variable, so the configuration can read them via `var.*`. 
This is handy when the configuration needs to make plan-vs-apply decisions: with the ARNs available as variables the code can compare the current identity (e.g. `data.aws_caller_identity.current.arn`) against the known plan/apply role ARN and branch on which phase is running.

#### Disabling Authentication

The `authentication` variable is required, so authentication must be either configured or explicitly disabled. Disable it by setting `authentication = null` or `authentication = { enabled = false }`. This is useful when authentication is managed at the Terraform Cloud project level or AWS credentials are provided externally via variable sets.

### Team access

This module supports assigning an existing team access to the created workspace.

To do this, pass a map to `var.team_access` using the team name as the key and either `access` or `permissions` to assign a team access to the workspace.

Example using a pre-existing role (see [this link](https://registry.terraform.io/providers/hashicorp/tfe/latest/docs/resources/team_access#access) for allowed values):

```hcl
team_access = {
  "MyTeamName" = {
    access = "write"
  }
}
```

Example using a custom role (see [this link](https://registry.terraform.io/providers/hashicorp/tfe/latest/docs/resources/team_access#permissions) for a list of keys and their allowed values):

```hcl
team_access = {
  "MyTeamName" = {
    permissions = {
      run_tasks         = false
      runs              = "apply"
      sentinel_mocks    = "read"
      state_versions    = "read-outputs"
      variables         = "write"
      workspace_locking = true
    }
  }
}
```

The above custom role is similar to the "write" pre-existing role, but blocks access to the workspace state (which is considered sensitive).

A team is looked up by name, so it has to exist before the plan starts. A team that is created in the same run as the workspace does not exist yet at that point. Pass the ID of such a team with `team_id` to skip the lookup:

```hcl
team_access = {
  "MyTeamName" = {
    access  = "write"
    team_id = tfe_team.example.id
  }
}
```

See the [team-access example](examples/team-access).

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.9.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | >= 4.0.0 |
| <a name="requirement_random"></a> [random](#requirement\_random) | >= 3.0.0 |
| <a name="requirement_tfe"></a> [tfe](#requirement\_tfe) | >= 0.67.1 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_tfe"></a> [tfe](#provider\_tfe) | >= 0.67.1 |

## Modules

| Name | Source | Version |
|------|--------|---------|
| <a name="module_auth"></a> [auth](#module\_auth) | ./modules/auth | n/a |
| <a name="module_tfe-workspace"></a> [tfe-workspace](#module\_tfe-workspace) | schubergphilis-ep/mcaf-workspace/tfe | ~> 3.2.0 |

## Resources

| Name | Type |
|------|------|
| [tfe_team_access.default](https://registry.terraform.io/providers/hashicorp/tfe/latest/docs/resources/team_access) | resource |
| [tfe_teams.default](https://registry.terraform.io/providers/hashicorp/tfe/latest/docs/data-sources/teams) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_authentication"></a> [authentication](#input\_authentication) | AWS OIDC authentication settings. Provide `oidc_settings` and `role_settings` to configure the IAM role(s). Disable it with `enabled = false` or by setting the variable to `null`. Phase-specific plan/apply roles take precedence over the run role, which acts as a fallback if provided. `role_settings.name` is shared and defaults to "TFEPipeline" followed by a PascalCase version of the workspace `name` when null; the plan/apply roles append `Plan`/`Apply` to it. | <pre>object({<br/>    enabled = optional(bool, true)<br/><br/>    oidc_settings = optional(object({<br/>      provider_arn  = string<br/>      audience      = optional(string, "aws.workload.identity")<br/>      project_name  = optional(string)<br/>      project_scope = optional(bool, false)<br/>      site_address  = optional(string, "app.terraform.io")<br/>    }))<br/><br/>    role_settings = optional(object({<br/>      name                     = optional(string)<br/>      path                     = optional(string, "/")<br/>      permissions_boundary_arn = optional(string)<br/>      postfix                  = optional(bool, true)<br/><br/>      # Also expose each role ARN as a Terraform-category workspace variable,<br/>      # in addition to the environment variable dynamic credentials require.<br/>      set_terraform_role_arn_variables = optional(bool, false)<br/><br/>      # Per-phase role definitions. The role is created only when set.<br/>      # Phase-specific plan/apply roles take precedence over the run role, which acts as a fallback if provided.<br/>      run = optional(object({<br/>        policy      = optional(string)<br/>        policy_arns = optional(set(string), [])<br/>      }))<br/>      plan = optional(object({<br/>        policy      = optional(string)<br/>        policy_arns = optional(set(string), [])<br/>      }))<br/>      apply = optional(object({<br/>        policy      = optional(string)<br/>        policy_arns = optional(set(string), [])<br/>      }))<br/>    }))<br/>  })</pre> | n/a | yes |
| <a name="input_name"></a> [name](#input\_name) | A name for the Terraform workspace | `string` | n/a | yes |
| <a name="input_agent_pool_id"></a> [agent\_pool\_id](#input\_agent\_pool\_id) | Agent pool ID, requires "execution\_mode" to be set to agent | `string` | `null` | no |
| <a name="input_allow_destroy_plan"></a> [allow\_destroy\_plan](#input\_allow\_destroy\_plan) | Whether destroy plans can be queued on the workspace | `bool` | `true` | no |
| <a name="input_assessments_enabled"></a> [assessments\_enabled](#input\_assessments\_enabled) | Whether to regularly run health assessments such as drift detection on the workspace | `bool` | `true` | no |
| <a name="input_auto_apply"></a> [auto\_apply](#input\_auto\_apply) | Whether to automatically apply changes when a Terraform plan is successful | `bool` | `false` | no |
| <a name="input_auto_apply_run_trigger"></a> [auto\_apply\_run\_trigger](#input\_auto\_apply\_run\_trigger) | Whether to automatically apply changes for runs that were created by run triggers from another workspace | `bool` | `false` | no |
| <a name="input_auto_destroy_activity_duration"></a> [auto\_destroy\_activity\_duration](#input\_auto\_destroy\_activity\_duration) | Duration string (e.g. "7d") after last activity when an auto-destroy run should be queued for this workspace | `string` | `null` | no |
| <a name="input_auto_destroy_at"></a> [auto\_destroy\_at](#input\_auto\_destroy\_at) | Absolute time (RFC3339, e.g. "2025-12-31T23:59:00Z") at which this workspace's resources should be automatically destroyed | `string` | `null` | no |
| <a name="input_branch"></a> [branch](#input\_branch) | The git branch to trigger the TFE workspace for | `string` | `"main"` | no |
| <a name="input_clear_text_env_variables"></a> [clear\_text\_env\_variables](#input\_clear\_text\_env\_variables) | An optional map with clear text environment variables | `map(string)` | `{}` | no |
| <a name="input_clear_text_hcl_variables"></a> [clear\_text\_hcl\_variables](#input\_clear\_text\_hcl\_variables) | An optional map with clear text HCL Terraform variables | `map(string)` | `{}` | no |
| <a name="input_clear_text_terraform_variables"></a> [clear\_text\_terraform\_variables](#input\_clear\_text\_terraform\_variables) | An optional map with clear text Terraform variables | `map(string)` | `{}` | no |
| <a name="input_description"></a> [description](#input\_description) | A description for the workspace | `string` | `null` | no |
| <a name="input_execution_mode"></a> [execution\_mode](#input\_execution\_mode) | Which execution mode to use | `string` | `"remote"` | no |
| <a name="input_file_triggers_enabled"></a> [file\_triggers\_enabled](#input\_file\_triggers\_enabled) | Whether to filter runs based on the changed files in a VCS push | `bool` | `true` | no |
| <a name="input_force_delete"></a> [force\_delete](#input\_force\_delete) | If true, the workspace will be force deleted even when resources are still under management | `bool` | `false` | no |
| <a name="input_github_app_installation_id"></a> [github\_app\_installation\_id](#input\_github\_app\_installation\_id) | The GitHub App installation ID to use | `string` | `null` | no |
| <a name="input_global_remote_state"></a> [global\_remote\_state](#input\_global\_remote\_state) | Allow all workspaces in the organization to read the state of this workspace | `bool` | `null` | no |
| <a name="input_notification_configuration"></a> [notification\_configuration](#input\_notification\_configuration) | Notification configuration, using name as key and config as value | <pre>map(object({<br/>    destination_type = string<br/>    enabled          = optional(bool, true)<br/>    url              = string<br/>    triggers = optional(list(string), [<br/>      "run:created",<br/>      "run:planning",<br/>      "run:needs_attention",<br/>      "run:applying",<br/>      "run:completed",<br/>      "run:errored",<br/>    ])<br/>  }))</pre> | `{}` | no |
| <a name="input_oauth_token_id"></a> [oauth\_token\_id](#input\_oauth\_token\_id) | The OAuth token ID of the VCS provider | `string` | `null` | no |
| <a name="input_project_id"></a> [project\_id](#input\_project\_id) | ID of the TFE project where the workspace should be created | `string` | `null` | no |
| <a name="input_queue_all_runs"></a> [queue\_all\_runs](#input\_queue\_all\_runs) | When set to false no initial run is queued and all runs triggered by a webhook will not be queued, necessary if you need to set variable sets after creation. | `bool` | `true` | no |
| <a name="input_region"></a> [region](#input\_region) | The default region of the account | `string` | `null` | no |
| <a name="input_remote_state_consumer_ids"></a> [remote\_state\_consumer\_ids](#input\_remote\_state\_consumer\_ids) | A set of workspace IDs set as explicit remote state consumers for this workspace | `set(string)` | `null` | no |
| <a name="input_repository_identifier"></a> [repository\_identifier](#input\_repository\_identifier) | The repository identifier to connect the workspace to | `string` | `null` | no |
| <a name="input_sensitive_env_variables"></a> [sensitive\_env\_variables](#input\_sensitive\_env\_variables) | An optional map with sensitive environment variables | `map(string)` | `{}` | no |
| <a name="input_sensitive_hcl_variables"></a> [sensitive\_hcl\_variables](#input\_sensitive\_hcl\_variables) | An optional map with sensitive HCL Terraform variables | <pre>map(object({<br/>    sensitive = string<br/>  }))</pre> | `{}` | no |
| <a name="input_sensitive_terraform_variables"></a> [sensitive\_terraform\_variables](#input\_sensitive\_terraform\_variables) | An optional map with sensitive Terraform variables | `map(string)` | `{}` | no |
| <a name="input_speculative_enabled"></a> [speculative\_enabled](#input\_speculative\_enabled) | Enables or disables speculative plans on PR/MR, enabled by default | `bool` | `true` | no |
| <a name="input_ssh_key_id"></a> [ssh\_key\_id](#input\_ssh\_key\_id) | The SSH key ID to assign to the workspace | `string` | `null` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | A mapping of tags to assign to resource | `map(string)` | `null` | no |
| <a name="input_team_access"></a> [team\_access](#input\_team\_access) | Map of team names and either type of fixed access or custom permissions to assign. Set `team_id` to skip the lookup of the team by name, which is needed when the team is created in the same run | <pre>map(object({<br/>    access  = optional(string, null)<br/>    team_id = optional(string, null)<br/><br/>    permissions = optional(object({<br/>      run_tasks         = bool<br/>      runs              = string<br/>      sentinel_mocks    = string<br/>      state_versions    = string<br/>      variables         = string<br/>      workspace_locking = bool<br/>    }), null)<br/>  }))</pre> | `{}` | no |
| <a name="input_terraform_organization"></a> [terraform\_organization](#input\_terraform\_organization) | The Terraform Enterprise organization to create the workspace in. If omitted, organization must be defined in the provider config. | `string` | `null` | no |
| <a name="input_terraform_version"></a> [terraform\_version](#input\_terraform\_version) | The version of Terraform to use for this workspace | `string` | `"latest"` | no |
| <a name="input_trigger_patterns"></a> [trigger\_patterns](#input\_trigger\_patterns) | List of glob patterns that describe the files Terraform Cloud monitors for changes. Trigger patterns are always appended to the root directory of the repository. Mutually exclusive with trigger-prefixes | `list(string)` | <pre>[<br/>  "modules/**/*"<br/>]</pre> | no |
| <a name="input_trigger_patterns_working_directory_recursive"></a> [trigger\_patterns\_working\_directory\_recursive](#input\_trigger\_patterns\_working\_directory\_recursive) | If true, include all nested files in the working directory; if false, match only its root. | `bool` | `false` | no |
| <a name="input_variable_set_ids"></a> [variable\_set\_ids](#input\_variable\_set\_ids) | Map of variable set ids to attach to the workspace | `map(string)` | `{}` | no |
| <a name="input_variable_set_names"></a> [variable\_set\_names](#input\_variable\_set\_names) | Set of variable set names to attach to the workspace | `set(string)` | `[]` | no |
| <a name="input_working_directory"></a> [working\_directory](#input\_working\_directory) | A relative path that Terraform will execute within | `string` | `"terraform"` | no |
| <a name="input_working_directory_without_vcs"></a> [working\_directory\_without\_vcs](#input\_working\_directory\_without\_vcs) | By default, `working_directory` is only set on Terraform Cloud workspaces that have a VCS repository connected. If true, it is also set when no VCS repository is connected. CLI-driven runs must then start from a directory whose path ends in `working_directory`; Terraform uploads the directory above it and executes in `working_directory`. | `bool` | `false` | no |
| <a name="input_workspace_tags"></a> [workspace\_tags](#input\_workspace\_tags) | A map of key value tags for this workspace | `map(string)` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_iam_role_arn"></a> [iam\_role\_arn](#output\_iam\_role\_arn) | ARN of the run-phase IAM role, or null when no run role is created |
| <a name="output_iam_role_arns"></a> [iam\_role\_arns](#output\_iam\_role\_arns) | Map of run phase (run/plan/apply) to the ARN of the created IAM role |
| <a name="output_workspace_id"></a> [workspace\_id](#output\_workspace\_id) | The Terraform Cloud workspace ID |
| <a name="output_workspace_name"></a> [workspace\_name](#output\_workspace\_name) | The Terraform Cloud workspace name |
<!-- END_TF_DOCS -->
