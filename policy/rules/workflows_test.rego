package workflows_test

import data.workflows

pinned := "example/action@3d3c42e5aac5ba805825da76410c181273ba90b1"

checkout := {"uses": "actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1", "with": {"persist-credentials": false}}

workflow(job) := {"permissions": {"contents": "read"}, "jobs": {"example": job}}

environment := "${{ inputs.cloud }}-${{ inputs.environment }}"

plan_job := {
	"runs-on": "ubuntu-latest",
	"environment": sprintf("%s-plan", [environment]),
	"steps": [checkout, {"run": "scripts/check-approval.sh \"$CLOUD-$ENVIRONMENT\""}],
}

apply_step := {"run": "terraform -chdir=\"$STACK\" apply -input=false change.tfplan"}

apply_job := {
	"runs-on": "ubuntu-latest",
	"needs": "plan",
	"environment": environment,
	"permissions": {"contents": "read", "id-token": "write"},
	"steps": [checkout, apply_step],
}

names := {
	"CLOUD": "${{ inputs.cloud }}",
	"ENVIRONMENT": "${{ inputs.environment }}",
	"STACK": "${{ inputs.cloud }}/environments/${{ inputs.environment }}",
	"GH_TOKEN": "${{ github.token }}",
}

apply_workflow(plan, apply) := {
	"permissions": {},
	"env": names,
	"defaults": {"run": {"shell": "bash"}},
	"jobs": {"plan": plan, "apply": apply},
}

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

test_refuses_an_approval_check_that_cannot_stop_the_apply if {
	check := plan_job.steps[1]
	every steps in [
		[checkout, {"run": sprintf("%s || true", [check.run])}],
		[checkout, {"run": "scripts/check-approval.sh aws-dev"}],
		[checkout, object.union(check, {"continue-on-error": true})],
		[checkout, object.union(check, {"if": "false"})],
		[checkout, object.union(check, {"env": {"CLOUD": "aws"}})],
		[checkout, object.union(check, {"shell": "true {0}"})],
		[checkout, {"run": "true > scripts/check-approval.sh"}, check],
		[object.union(checkout, {"with": {"ref": "other"}}), check],
	] {
		plan := object.union(plan_job, {"steps": steps})
		count(workflows.deny) == 1 with input as apply_workflow(plan, apply_job)
	}
	every change in [
		{"continue-on-error": true},
		{"env": {"ENVIRONMENT": "dev"}},
		{"env": {"BASH_ENV": "x"}},
		{"container": "x"},
		{"defaults": {"run": {"shell": "true {0}"}}},
	] {
		count(workflows.deny) == 1 with input as apply_workflow(object.union(plan_job, change), apply_job)
	}
	every change in [{"env": {"CLOUD": "aws"}}, {"env": {"BASH_ENV": "x"}}, {"defaults": {"run": {"shell": "true {0}"}}}] {
		count(workflows.deny) == 1 with input as object.union(apply_workflow(plan_job, apply_job), change)
	}
}

test_refuses_a_job_that_could_run_without_the_approval if {
	every change in [{"if": "always()"}, {"container": "x"}, {"env": {"BASH_ENV": "x"}}, {"runs-on": "self-hosted"}] {
		count(workflows.deny) == 1 with input as apply_workflow(plan_job, object.union(apply_job, change))
	}
}

test_refuses_anything_else_where_infrastructure_can_change if {
	every step in [
		{"run": "scripts/deploy.sh"},
		{"run": "az group delete --name x"},
		{"run": "aws s3 rm s3://x"},
		{"run": "terraform -chdir=$(scripts/deploy.sh) apply -input=false change.tfplan"},
		{"run": "terraform -chdir=x;aws apply -input=false change.tfplan"},
		{"uses": pinned},
		object.union(apply_step, {"shell": "x {0}"}),
		object.union(apply_step, {"env": {"BASH_ENV": "x"}}),
		object.union(checkout, {"with": {"repository": "other/other"}}),
	] {
		job := object.union(apply_job, {"steps": [step]})
		count(workflows.deny) == 1 with input as apply_workflow(plan_job, job)
	}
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
		{"run": "true", "env": {"ARM_CLIENT_SECRET": "x"}},
		{"uses": pinned, "with": {"creds": "x"}},
		{"run": "true", "env": {"OTHER": "${{ secrets.KEY }}"}},
		{"run": "echo ${{ secrets['KEY'] }}"},
		{"run": "echo ${{ toJSON(secrets) }}"},
	] {
		count(workflows.deny) == 1 with input as workflow({"steps": [step]})
	}
}

test_refuses_to_hand_secrets_to_another_workflow if {
	count(workflows.deny) == 1 with input as workflow({"uses": pinned, "secrets": "inherit"})
}

test_refuses_actions_that_can_change_under_the_same_name if {
	every action in ["actions/checkout@v7", "actions/checkout@main", "actions/checkout"] {
		count(workflows.deny) == 1 with input as workflow({"steps": [{"uses": action}]})
	}
}
