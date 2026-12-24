# Rules for a Terraform plan. `deny` stops a change. `unchecked` lists what a person must read,
# because its value is only known after the change.
package terraform

deny := set()

unchecked := set()
