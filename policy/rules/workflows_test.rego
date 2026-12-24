package workflows_test

import data.workflows

pinned := "actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1"

workflow(job) := {"permissions": {"contents": "read"}, "jobs": {"example": job}}

environment := "${{ inputs.cloud }}-${{ inputs.environment }}"

plan_job := {
	"environment": sprintf("%s-plan", [environment]),
	"steps": [{"run": "scripts/check-approval.sh \"$CLOUD-$ENVIRONMENT\""}],
}

apply_job := {
	"needs": "plan",
	"environment": environment,
	"permissions": {"contents": "read", "id-token": "write"},
	"steps": [{"uses": pinned}, {"run": "terraform apply -input=false change.tfplan"}],
}

apply_workflow(plan, apply) := {"permissions": {}, "jobs": {"plan": plan, "apply": apply}}

test_allows_applying_an_approved_plan if {
	count(workflows.deny) == 0 with input as apply_workflow(plan_job, apply_job)
}

test_refuses_to_apply_in_any_other_environment if {
	every other in [sprintf("%s-plan", [environment]), "production", {"name": environment}] {
		job := object.union(apply_job, {"environment": other})
		count(workflows.deny) == 1 with input as apply_workflow(plan_job, job)
	}
	without := object.remove(apply_job, ["environment", "permissions"])
	count(workflows.deny) == 1 with input as apply_workflow(plan_job, without)
}

test_refuses_to_apply_without_the_approval_check if {
	count(workflows.deny) == 1 with input as apply_workflow(plan_job, object.remove(apply_job, ["needs"]))
	unchecked := object.union(plan_job, {"steps": [{"run": "terraform plan"}]})
	count(workflows.deny) == 1 with input as apply_workflow(unchecked, apply_job)
}

test_refuses_to_change_infrastructure_in_any_other_way if {
	every command in [
		"terraform apply -auto-approve",
		"terraform apply",
		"terraform destroy change.tfplan",
		"terraform import aws_s3_bucket.this name",
		"terraform state rm module.site",
		"terraform force-unlock 1",
		"terraform \\\n  apply",
		"terraform \"apply\"",
		"tofu apply change.tfplan",
		"terraform apply change.tfplan && terraform apply",
	] {
		job := object.union(apply_job, {"steps": [{"run": command}]})
		count(workflows.deny) == 1 with input as apply_workflow(plan_job, job)
	}
}

test_refuses_cloud_credentials_without_an_environment if {
	job := {"permissions": {"id-token": "write"}, "steps": []}
	count(workflows.deny) == 1 with input as workflow(job)
}

test_refuses_cloud_credentials_for_the_whole_workflow if {
	every permissions in [{"id-token": "write"}, "write-all"] {
		count(workflows.deny) == 1 with input as {"permissions": permissions, "jobs": {}}
	}
}

test_refuses_a_workflow_that_does_not_limit_its_token if {
	count(workflows.deny) == 1 with input as {"jobs": {}}
}

test_refuses_long_lived_keys if {
	every step in [
		{"uses": pinned, "with": {"aws-access-key-id": "x"}},
		{"run": "true", "env": {"AWS_SECRET_ACCESS_KEY": "x"}},
	] {
		count(workflows.deny) == 1 with input as workflow({"steps": [step]})
	}
}

test_refuses_actions_that_can_change_under_the_same_name if {
	every action in ["actions/checkout@v7", "actions/checkout@main", "actions/checkout"] {
		count(workflows.deny) == 1 with input as workflow({"steps": [{"uses": action}]})
	}
}
