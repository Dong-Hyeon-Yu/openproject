# frozen_string_literal: true

#-- copyright
# OpenProject is an open source project management software.
# Copyright (C) the OpenProject GmbH
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License version 3.
#
# OpenProject is a fork of ChiliProject, which is a fork of Redmine. The copyright follows:
# Copyright (C) 2006-2013 Jean-Philippe Lang
# Copyright (C) 2010-2013 the ChiliProject Team
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program. If not, see <https://www.gnu.org/licenses/>.
#
# See COPYRIGHT and LICENSE files for more details.
#++

require_relative "../../spec_helper"

RSpec.describe LdapDepartments::SynchronizeUserService, with_ee: %i[ldap_groups] do
  subject(:service_call) { described_class.new(user).call }

  let(:ldap_auth_source) do
    create(:ldap_auth_source,
           base_dn: "dc=example,dc=com",
           attr_login: "uid",
           filter_string: "(objectClass=person)")
  end
  let(:tree) do
    create(:ldap_synchronized_tree,
           ldap_auth_source:,
           base_dn: "dc=example,dc=com",
           source_type: :user_attribute,
           department_name_attribute: "department",
           name_prefix: "[부서] ")
  end
  let(:user) { create(:user, login: "jdoe", ldap_auth_source:) }
  let!(:team) { create(:group, members: [user]) }
  let(:user_entries) { [] }

  def user_entry(department)
    entry = Net::LDAP::Entry.new("uid=jdoe,dc=example,dc=com")
    entry[:objectClass] = ["person"]
    entry[:uid] = ["jdoe"]
    entry[:department] = [department] unless department.nil?
    entry
  end

  before do
    tree
    user_entries << user_entry("Platform")
    connection = instance_double(Net::LDAP)
    allow(ldap_auth_source).to receive(:with_connection).and_yield(connection)
    allow(connection).to receive(:search) { |**_opts, &block| user_entries.each(&block) }
  end

  it "creates a current department at first login without assigning privileges" do
    result = nil
    expect { result = described_class.new(user).call }
      .to change(Group.organizational_units, :count).by(1)
      .and change(LdapDepartments::Membership, :count).by(1)

    department = Group.organizational_units.find_by!(lastname: "[부서] Platform")
    expect(result).to be_success
    expect(department.users).to contain_exactly(user)
    expect(Member.where(principal: department)).to be_empty
    expect(user.reload.admin).to be(false)
    expect(user.projects).to be_empty
    expect(team.reload.users).to include(user)
  end

  it "preserves a manual Reader role and team through department moves and revocation" do
    described_class.new(user).call
    reader = Role.find_by(name: "Reader") || create(:project_role, name: "Reader", permissions: [:view_project])
    member = create(:member, principal: user, project: create(:project), roles: [reader])
    old_department = Group.organizational_units.find_by!(lastname: "[부서] Platform")

    user_entries.replace([user_entry("연구개발")])
    expect(service_call).to be_success
    new_department = Group.organizational_units.find_by!(lastname: "[부서] 연구개발")
    expect(old_department.reload.users).not_to include(user)
    expect(new_department.users).to contain_exactly(user)
    expect(member.reload.roles).to contain_exactly(reader)
    expect(team.reload.users).to include(user)
    expect { described_class.new(user).call }
      .to not_change(LdapDepartments::Membership, :count)
      .and not_change(GroupUser, :count)

    user_entries.replace([user_entry(" ")])
    expect(described_class.new(user).call).to be_success
    expect(new_department.reload.users).not_to include(user)
    expect(member.reload.roles).to contain_exactly(reader)
    expect(team.reload.users).to include(user)
    expect(user.reload).to be_active
  end

  it "relocates a user from an OU-tree department on login" do
    other_ldap = create(:ldap_auth_source,
                        name: "Other OU connection",
                        base_dn: "ou=legacy,dc=example,dc=com")
    old_tree = create(:ldap_synchronized_tree,
                      ldap_auth_source: other_ldap,
                      base_dn: "ou=legacy,dc=example,dc=com",
                      source_type: :organizational_unit)
    old_sync = create(:ldap_synchronized_department,
                      synchronized_tree: old_tree,
                      group: create(:department, lastname: "Old OU"),
                      dn: "ou=Old,ou=legacy,dc=example,dc=com")
    old_sync.add_members!([user])

    expect(service_call).to be_success

    new_sync = tree.synchronized_departments.find_by!(source_key: "platform")
    expect(old_sync.group.reload.users).not_to include(user)
    expect(old_sync.users.reload).to be_empty
    expect(new_sync.group.reload.users).to contain_exactly(user)
    expect(team.reload.users).to include(user)
  end

  it "relocates a user from another connection's attribute department on login" do
    other_ldap = create(:ldap_auth_source, name: "Other attribute connection")
    other_tree = create(:ldap_synchronized_tree,
                        ldap_auth_source: other_ldap,
                        source_type: :user_attribute,
                        department_name_attribute: "department",
                        name_prefix: "[부서] ")
    old_sync = create(:ldap_synchronized_department,
                      synchronized_tree: other_tree,
                      group: create(:department, lastname: "Other connection"),
                      dn: nil,
                      source_key: "platform")
    old_sync.add_members!([user])

    expect(service_call).to be_success

    new_sync = tree.synchronized_departments.find_by!(source_key: "platform")
    expect(old_sync.group.reload.users).not_to include(user)
    expect(old_sync.users.reload).to be_empty
    expect(old_sync.reload.users_count).to eq(0)
    expect(new_sync.group.reload.users).to contain_exactly(user)
    expect(team.reload.users).to include(user)
  end

  context "when the LDAP groups feature is not allowed" do
    before do
      allow(EnterpriseToken).to receive(:allows_to?).with(:ldap_groups).and_return(false)
    end

    it "returns failure without creating department memberships" do
      expect(service_call).to be_failure
      expect(LdapDepartments::Membership.none?).to be(true)

      expect(team.reload.users).to include(user)
    end
  end

  context "with the feature explicitly unlocked, without a license token", with_config: { unlocked_features: ["ldap_groups"] } do
    it "preserves authorized CE synchronization" do
      expect(EnterpriseToken.allows_to?(:ldap_groups)).to be(true)
      expect(service_call).to be_success
    end
  end

  it "does not replace a current department when login returns multiple entries" do
    sync = LdapDepartments::SynchronizeAttributeTreeService.new(tree).synchronize_value("Platform")
    sync.add_members!([user])
    user_entries << user_entry("Other")

    expect(service_call).not_to be_success
    expect(sync.group.reload.users).to include(user)
  end
end
