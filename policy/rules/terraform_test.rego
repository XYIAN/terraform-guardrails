package terraform_test

import data.terraform

resource(type, change) := {
	"address": sprintf("%s.this", [type]),
	"module_address": "module.example",
	"type": type,
	"change": object.union({"actions": ["create"], "after": {}, "after_unknown": {}}, change),
}

plan(resources) := {"resource_changes": resources}

policy(statement) := json.marshal({"Version": "2012-10-17", "Statement": [statement]})

closed := {
	"block_public_acls": true,
	"block_public_policy": true,
	"ignore_public_acls": true,
	"restrict_public_buckets": true,
}

bucket := resource("aws_s3_bucket", {})

trust(condition) := resource("aws_iam_role", {"after": {"assume_role_policy": policy({
	"Effect": "Allow",
	"Principal": {"Federated": "arn"},
	"Action": "sts:AssumeRoleWithWebIdentity",
	"Condition": condition,
})}})

test_refuses_to_delete_or_replace_what_cannot_be_restored if {
	every type in ["aws_s3_bucket", "aws_kms_key", "aws_iam_openid_connect_provider"] {
		every actions in [["delete"], ["delete", "create"], ["create", "delete"]] {
			count(terraform.deny) == 1 with input as plan([resource(type, {"actions": actions})])
		}
	}
}

test_allows_deleting_other_resources if {
	count(terraform.deny) == 0 with input as plan([resource("aws_iam_role", {"actions": ["delete"], "after": null})])
}

test_refuses_a_bucket_without_a_public_access_block if {
	count(terraform.deny) == 1 with input as plan([bucket])
}

test_refuses_a_block_that_is_partly_open if {
	every setting in object.keys(closed) {
		block := resource("aws_s3_bucket_public_access_block", {"after": object.union(closed, {setting: false})})
		count(terraform.deny) == 1 with input as plan([bucket, block])
	}
}

test_refuses_a_block_that_belongs_to_another_module if {
	block := object.union(
		resource("aws_s3_bucket_public_access_block", {"after": closed}),
		{"module_address": "module.other"},
	)
	count(terraform.deny) == 1 with input as plan([bucket, block])
}

test_allows_a_closed_bucket if {
	block := resource("aws_s3_bucket_public_access_block", {"after": closed})
	count(terraform.deny) == 0 with input as plan([bucket, block])
}

test_refuses_policies_that_allow_too_much if {
	every statement in [
		{"Effect": "Allow", "Action": "*", "Resource": "arn"},
		{"Effect": "Allow", "Action": ["s3:GetObject", "iam:*"], "Resource": "arn"},
		{"Effect": "Allow", "Action": "s3:GetObject", "Resource": "arn", "Principal": "*"},
		{"Effect": "Allow", "Action": "s3:GetObject", "Resource": "arn", "Principal": {"AWS": "*"}},
		{"Effect": "Allow", "Action": "s3:GetObject", "Resource": "arn", "Principal": {"AWS": ["arn", "*"]}},
		{"Effect": "Allow", "NotAction": "s3:GetObject", "Resource": "arn"},
	] {
		role_policy := resource("aws_iam_role_policy", {"after": {"policy": policy(statement)}})
		count(terraform.deny) == 1 with input as plan([role_policy])
	}
}

test_allows_policies_that_name_their_actions if {
	every statement in [
		{"Effect": "Allow", "Action": ["s3:GetObject", "s3:GetBucket*"], "Resource": "arn"},
		{"Effect": "Deny", "Action": "s3:*", "Resource": "arn", "Principal": "*"},
	] {
		role_policy := resource("aws_iam_role_policy", {"after": {"policy": policy(statement)}})
		count(terraform.deny) == 0 with input as plan([role_policy])
	}
}

test_allows_trust_in_one_github_environment if {
	condition := {"StringEquals": {"token.actions.githubusercontent.com:sub": "repo:o@1/r@2:environment:prod"}}
	count(terraform.deny) == 0 with input as plan([trust(condition)])
}

test_refuses_wider_trust_in_github if {
	every condition in [
		{},
		{"StringEquals": {"token.actions.githubusercontent.com:aud": "sts.amazonaws.com"}},
		{"StringLike": {"token.actions.githubusercontent.com:sub": "repo:o/r:environment:prod"}},
		{"StringEquals": {"token.actions.githubusercontent.com:sub": "repo:o/r:ref:refs/heads/main"}},
		{"StringEquals": {"token.actions.githubusercontent.com:sub": "repo:o/r:*"}},
		{"StringEquals": {"token.actions.githubusercontent.com:sub": ["repo:o/r:environment:prod", "repo:o/r:pull_request"]}},
	] {
		count(terraform.deny) == 1 with input as plan([trust(condition)])
	}
}

test_reports_a_policy_that_is_not_known_yet if {
	unknown := resource("aws_s3_bucket_policy", {"after": {}, "after_unknown": {"policy": true}})
	count(terraform.unchecked) == 1 with input as plan([unknown])
	count(terraform.deny) == 0 with input as plan([unknown])
}
