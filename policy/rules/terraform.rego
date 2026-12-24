# Rules for a Terraform plan. `deny` stops a change. `unchecked` lists what a person must read,
# because its value is only known after the change.
package terraform

changes := input.resource_changes

# Deleting these loses data, or locks everybody out.
irreplaceable := {"aws_s3_bucket", "aws_kms_key", "aws_iam_openid_connect_provider"}

deny contains sprintf("%s: this resource must not be deleted or replaced.", [change.address]) if {
	some change in changes
	change.type in irreplaceable
	"delete" in change.change.actions
}

deny contains sprintf("%s: the bucket needs a public access block with all four settings on.", [bucket.address]) if {
	some bucket in changes
	bucket.type == "aws_s3_bucket"
	not "delete" in bucket.change.actions
	not has_public_access_block(bucket)
}

has_public_access_block(bucket) if {
	some block in changes
	block.type == "aws_s3_bucket_public_access_block"
	module_of(block) == module_of(bucket)
	block.change.after.block_public_acls
	block.change.after.block_public_policy
	block.change.after.ignore_public_acls
	block.change.after.restrict_public_buckets
}

module_of(change) := object.get(change, "module_address", "")

deny contains sprintf("%s: a policy must not allow every action.", [policy.address]) if {
	some policy in policies
	some statement in policy.allowed
	allows_every_action(statement)
}

allows_every_action(statement) if "NotAction" in object.keys(statement)

allows_every_action(statement) if {
	some action in as_list(statement.Action)
	regex.match(`^(\*|[a-z0-9-]+:\*)$`, action)
}

deny contains sprintf("%s: a policy must not allow everyone.", [policy.address]) if {
	some policy in policies
	some statement in policy.allowed
	allows_everyone(statement)
}

allows_everyone(statement) if statement.Principal == "*"

allows_everyone(statement) if "*" in as_list(statement.Principal.AWS)

deny contains sprintf("%s: GitHub must be trusted for one environment only, with StringEquals.", [policy.address]) if {
	some policy in policies
	some statement in policy.allowed
	"sts:AssumeRoleWithWebIdentity" in as_list(statement.Action)
	not trusts_one_environment(statement)
}

trusts_one_environment(statement) if {
	subject := statement.Condition.StringEquals["token.actions.githubusercontent.com:sub"]
	regex.match(`^repo:[^:*]+:environment:[A-Za-z0-9-]+$`, subject)
}

unchecked contains sprintf("%s: %s is not known yet.", [change.address, attribute]) if {
	some change in changes
	some attribute in policy_attributes
	change.change.after_unknown[attribute] == true
}

policy_attributes := {"policy", "assume_role_policy"}

policies contains {"address": change.address, "allowed": allowed} if {
	some change in changes
	some attribute in policy_attributes
	document := json.unmarshal(change.change.after[attribute])
	allowed := [statement | some statement in as_list(document.Statement); statement.Effect == "Allow"]
}

as_list(value) := value if is_array(value)

as_list(value) := [value] if not is_array(value)
