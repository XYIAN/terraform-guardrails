# Rules for a Terraform plan, whatever the cloud. `deny` stops a change. `unchecked` lists what a
# person must look at, because its value is only known after the change.
package terraform

changes := input.resource_changes

deny contains sprintf("%s: the apply workflow does not delete or replace anything.", [change.address]) if {
	some change in changes
	"delete" in change.change.actions
}

as_list(value) := value if is_array(value)

as_list(value) := [value] if not is_array(value)
