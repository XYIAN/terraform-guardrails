# Rules for a GitHub workflow of this repository.
package workflows

long_lived_keys := {"aws-access-key-id", "aws-secret-access-key", "aws_access_key_id", "aws_secret_access_key"}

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
	some step in input.jobs[job.needs].steps
	startswith(step.run, "scripts/check-approval.sh ")
}

deny contains sprintf("%s: infrastructure only changes by applying the saved plan.", [name]) if {
	some name in jobs_that_change_infrastructure
	some script in changing_scripts(input.jobs[name])
	not regex.match(`^terraform (-chdir=\S+ )?apply -input=false change\.tfplan\s*$`, script)
}

jobs_that_change_infrastructure contains name if {
	some name, job in input.jobs
	count(changing_scripts(job)) > 0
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

deny contains sprintf("%s: name the full commit of the action.", [action]) if {
	walk(input, [path, action])
	path[count(path) - 1] == "uses"
	not regex.match(`@[0-9a-f]{40}$`, action)
}
