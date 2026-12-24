# Rules for a GitHub workflow of this repository.
package workflows

long_lived_keys := {
	"aws-access-key-id", "aws-secret-access-key", "aws_access_key_id", "aws_secret_access_key",
	"arm_access_key", "arm_client_secret", "arm_sas_token", "client-secret", "creds",
}

approval_check := "scripts/check-approval.sh \"$CLOUD-$ENVIRONMENT\""

open_state := "scripts/open-state.sh \"$CLOUD\" \"$ENVIRONMENT\""

apply_plan := "terraform -chdir=\"$STACK\" apply -input=false change.tfplan"

# With other settings, these actions can fetch other code or run a command.
accepted_actions := {
	"actions/checkout": {"persist-credentials": false},
	"actions/download-artifact": {"name": "change", "path": "${{ env.STACK }}"},
	"aws-actions/configure-aws-credentials": {
		"role-to-assume": "${{ vars.AWS_ROLE_ARN }}",
		"aws-region": "${{ vars.AWS_REGION }}",
	},
	"jdx/mise-action": {"cache": false},
}

settings_of_the_workflow := {
	"CLOUD": "${{ inputs.cloud }}",
	"ENVIRONMENT": "${{ inputs.environment }}",
	"STACK": "${{ inputs.cloud }}/environments/${{ inputs.environment }}",
	"GH_TOKEN": "${{ github.token }}",
}

deny contains "The workflow must limit its token with permissions." if not has_permissions

has_permissions if "permissions" in object.keys(input)

deny contains "Cloud credentials must be asked for by one job, not by the whole workflow." if {
	can_get_cloud_credentials(input.permissions)
}

deny contains sprintf("%s: a job with cloud credentials needs an environment.", [name]) if {
	some name, job in input.jobs
	can_get_cloud_credentials(job.permissions)
	not job.environment
}

can_get_cloud_credentials(permissions) if permissions == "write-all"

can_get_cloud_credentials(permissions) if permissions["id-token"] == "write"

approved_environment := "${{ inputs.cloud }}-${{ inputs.environment }}"

deny contains sprintf("%s: a job that changes infrastructure must wait for the approval of its environment.", [name]) if {
	some name in jobs_that_change_infrastructure
	object.get(input.jobs[name], "environment", "") != approved_environment
}

deny contains sprintf("%s: a job that changes infrastructure needs the job that checks the approval.", [name]) if {
	some name in jobs_that_change_infrastructure
	not follows_the_approval_check(input.jobs[name])
}

follows_the_approval_check(job) if {
	input.env == settings_of_the_workflow
	input.defaults == {"run": {"shell": "bash"}}
	is_plain(job, set())
	check := input.jobs[job.needs]
	is_plain(check, {"if"})

	# Nothing may run before the check, because it could change the check.
	is_accepted_action(check.steps[0])
	check.steps[1].run == approval_check
	has_only(check.steps[1], {"name", "run"})
}

# Other keys, such as if, continue-on-error or container, could get around the approval.
is_plain(job, more) if {
	has_only(job, {"name", "needs", "runs-on", "timeout-minutes", "environment", "permissions", "env", "steps"} | more)
	job["runs-on"] == "ubuntu-latest"
	every name in object.keys(object.get(job, "env", {})) {
		regex.match(`^(ARM|TF_VAR)_`, name)
	}
}

has_only(value, keys) if object.keys(value) - keys == set()

deny contains sprintf("%s: infrastructure only changes by applying the saved plan.", [name]) if {
	some name in jobs_that_change_infrastructure
	some step in input.jobs[name].steps
	not is_accepted(step)
}

is_accepted(step) if {
	step.run == apply_plan
	has_only(step, {"name", "run"})
}

is_accepted(step) if {
	step.run == open_state
	has_only(step, {"name", "run", "env"})
	every name in object.keys(object.get(step, "env", {})) {
		regex.match(`^(AWS|AZURE)_STATE_`, name)
	}
}

is_accepted(step) if is_accepted_action(step)

is_accepted_action(step) if {
	step["with"] == accepted_actions[split(step.uses, "@")[0]]
	has_only(step, {"name", "uses", "with", "if"})
}

jobs_that_change_infrastructure contains name if {
	some name, job in input.jobs
	count(changing_scripts(job)) > 0
}

# Such a job signs in with the identity that can change things, whatever its steps look like.
jobs_that_change_infrastructure contains name if {
	some name, job in input.jobs
	can_get_cloud_credentials(job.permissions)
	job.environment != sprintf("%s-plan", [approved_environment])
}

changing_scripts(job) := {step.run |
	some step in job.steps
	regex.match(`(?s)\b(terraform|tofu|terragrunt)\b.*\b(apply|destroy|import|state|taint|untaint|force-unlock)\b`, step.run)
}

deny contains sprintf("%s: use a role for one run, not a long-lived key.", [key]) if {
	walk(input, [path, _])
	key := path[count(path) - 1]
	lower(key) in long_lived_keys
}

deny contains "The workflows of this repository use no secrets." if {
	walk(input, [_, value])
	is_string(value)
	regex.match(`(?i)\$\{\{[^}]*\bsecrets\b`, value)
}

deny contains "The workflows of this repository use no secrets." if {
	some job in input.jobs
	"secrets" in object.keys(job)
}

deny contains sprintf("%s: name the full commit of the action.", [action]) if {
	walk(input, [path, action])
	path[count(path) - 1] == "uses"
	not regex.match(`@[0-9a-f]{40}$`, action)
}
