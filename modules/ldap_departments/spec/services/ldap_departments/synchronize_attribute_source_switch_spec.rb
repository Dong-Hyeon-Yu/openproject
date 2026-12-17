# frozen_string_literal: true

require_relative "../../spec_helper"

RSpec.describe LdapDepartments::SynchronizationService, "OU to attribute source switch" do
  it "reconciles old OU mappings while retaining teams and Reader" do
    ldap = create(:ldap_auth_source,
                  base_dn: "dc=example,dc=com",
                  attr_login: "uid",
                  filter_string: "(objectClass=person)")
    tree = create(:ldap_synchronized_tree,
                  ldap_auth_source: ldap,
                  base_dn: "dc=example,dc=com")
    user = create(:user, login: "jdoe", ldap_auth_source: ldap)
    old_parent = create(:department, lastname: "Old parent")
    old_group = create(:department, lastname: "Old department", parent: old_parent)
    old_sync = create(:ldap_synchronized_department,
                      synchronized_tree: tree,
                      ldap_auth_source: ldap,
                      group: old_group,
                      dn: "ou=Old department,ou=Old parent,dc=example,dc=com")
    old_sync.add_members!([user])
    team = create(:group, members: [user])
    team_filter = create(:ldap_synchronized_filter,
                         ldap_auth_source: ldap,
                         base_dn: "ou=teams,dc=example,dc=com")
    reader = Role.find_by(name: "Reader") || create(:project_role, name: "Reader", permissions: [:view_project])
    member = create(:member, principal: user, project: create(:project), roles: [reader])
    connection = instance_double(Net::LDAP)
    entry = Net::LDAP::Entry.new("uid=jdoe,dc=example,dc=com")
    entry[:uid] = ["jdoe"]
    entry[:givenName] = ["Given"]
    entry[:sn] = ["Surname"]
    entry[:mail] = ["jdoe@example.com"]
    entry[:department] = ["Fresh"]
    allow(ldap).to receive(:with_connection).and_yield(connection)
    allow(connection).to receive(:search) { |**_options, &block| block.call(entry) }

    tree.update!(source_type: :user_attribute,
                 department_name_attribute: "department",
                 name_prefix: "[부서] ")
    described_class.new.synchronize_tree(tree)

    expect(LdapDepartments::SynchronizedDepartment.exists?(old_sync.id)).to be(false)
    expect(old_group.reload.users).not_to include(user)
    expect(old_group.parent_id).to eq(old_parent.id)
    expect(old_parent.reload).to be_present
    expect(tree.synchronized_departments.pluck(:source_key)).to contain_exactly("fresh")
    expect(tree.synchronized_departments.first.group.users).to contain_exactly(user)
    expect(team.reload.users).to include(user)
    expect(team_filter.reload).to be_present
    expect(member.reload.roles).to contain_exactly(reader)
  end
end
