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

deny contains sprintf("%s: a job that changes infrastructure needs an environment.", [name]) if {
	some name in jobs_that_change_infrastructure
	not input.jobs[name].environment
}

deny contains sprintf("%s: a job that changes infrastructure needs the job that made the plan.", [name]) if {
	some name in jobs_that_change_infrastructure
	not input.jobs[name].needs
}

deny contains sprintf("%s: '%s' does not apply a saved plan.", [name, command]) if {
	some name, commands in changing_commands
	some command in commands
	not regex.match(`^terraform\s+(-\S+\s+)*apply\s+(-\S+\s+)*[^-\s]\S*\.tfplan$`, command)
}

jobs_that_change_infrastructure contains name if {
	some name, commands in changing_commands
	count(commands) > 0
}

changing_commands[name] := {trim_space(command) |
	some step in input.jobs[name].steps
	some command in regex.find_n(`terraform\s+(-\S+\s+)*(apply|destroy)\b[^\n;&|]*`, step.run, -1)
} if {
	some name, _ in input.jobs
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
