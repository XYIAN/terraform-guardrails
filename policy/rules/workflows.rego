# Rules for a GitHub workflow of this repository.
package workflows

long_lived_keys := {
	"aws-access-key-id", "aws-secret-access-key", "aws_access_key_id", "aws_secret_access_key",
	"arm_access_key", "arm_client_secret", "arm_sas_token", "client-secret", "creds",
}

approval_check := "scripts/check-approval.sh \"$CLOUD-$ENVIRONMENT\""

open_state := "scripts/open-state.sh \"$CLOUD\" \"$ENVIRONMENT\""

accepted_actions := {"actions/checkout", "actions/download-artifact", "actions/upload-artifact", "aws-actions/configure-aws-credentials", "jdx/mise-action"}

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
	not "if" in object.keys(job)
	input.env.CLOUD == "${{ inputs.cloud }}"
	input.env.ENVIRONMENT == "${{ inputs.environment }}"
	check := input.jobs[job.needs]
	not check["continue-on-error"]
	count({"CLOUD", "ENVIRONMENT"} & object.keys(object.get(check, "env", {}))) == 0
	some step in check.steps
	step.run == approval_check

	# Any other key, such as if or continue-on-error, could make the check useless.
	object.keys(step) - {"name", "run"} == set()
}

deny contains sprintf("%s: infrastructure only changes by applying the saved plan.", [name]) if {
	some name in jobs_that_change_infrastructure
	some step in input.jobs[name].steps
	not is_accepted(step)
}

is_accepted(step) if step.run == open_state

is_accepted(step) if regex.match(`^terraform (-chdir=\S+ )?apply -input=false change\.tfplan\s*$`, step.run)

is_accepted(step) if split(step.uses, "@")[0] in accepted_actions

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
	regex.match(`(?i)\bsecrets\s*[.\[]`, value)
}

deny contains sprintf("%s: name the full commit of the action.", [action]) if {
	walk(input, [path, action])
	path[count(path) - 1] == "uses"
	not regex.match(`@[0-9a-f]{40}$`, action)
}
