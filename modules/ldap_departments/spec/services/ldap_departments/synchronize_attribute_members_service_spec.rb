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

RSpec.describe LdapDepartments::SynchronizeAttributeMembersService do
  subject(:service_call) { described_class.new(tree).call }

  let(:ldap_auth_source) do
    create(:ldap_auth_source,
           base_dn: "dc=example,dc=com",
           attr_login: "uid",
           attr_firstname: "givenName",
           attr_lastname: "sn",
           attr_mail: "mail")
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
  let(:team) { create(:group, members: [user]) }
  let(:reader) { Role.find_by(name: "Reader") || create(:project_role, name: "Reader", permissions: [:view_project]) }
  let(:project) { create(:project) }
  let(:project_member) { create(:member, principal: user, project:, roles: [reader]) }
  let(:user_entries) { [] }

  def user_entry(department)
    entry = Net::LDAP::Entry.new("uid=jdoe,dc=example,dc=com")
    entry[:objectClass] = ["person"]
    entry[:uid] = ["jdoe"]
    entry[:givenName] = ["Given"]
    entry[:sn] = ["Surname"]
    entry[:mail] = ["jdoe@example.com"]
    entry[:department] = [department] unless department.nil?
    entry
  end

  def synchronize_department(value)
    LdapDepartments::SynchronizeAttributeTreeService.new(tree).synchronize_value(value)
  end

  before do
    team
    project_member
    connection = instance_double(Net::LDAP)
    allow(ldap_auth_source).to receive(:with_connection).and_yield(connection)
    allow(connection).to receive(:search) { |**_opts, &block| user_entries.each(&block) }
  end

  it "moves a user without changing team membership or Reader access" do
    old_sync = synchronize_department("Old")
    new_sync = synchronize_department("New")
    old_sync.add_members!([user])
    user_entries << user_entry("New")

    expect(service_call).to be_success

    expect(old_sync.group.reload.users).not_to include(user)
    expect(new_sync.group.reload.users).to contain_exactly(user)
    expect(team.reload.users).to include(user)
    expect(project_member.reload.principal).to eq(user)
    expect(project_member.roles).to contain_exactly(reader)
  end

  it "does not assign a missing attribute to a legacy nil-key department" do
    tree.update!(source_type: :organizational_unit, department_name_attribute: nil, name_prefix: nil)
    create(:ldap_synchronized_department,
           synchronized_tree: tree,
           group: create(:department, lastname: "Legacy"),
           dn: "ou=Legacy,dc=example,dc=com",
           source_key: nil)
    tree.update!(source_type: :user_attribute, department_name_attribute: "department", name_prefix: "[부서] ")
    user_entries << user_entry(nil)

    expect { expect(service_call).to be_success }
      .to not_change(LdapDepartments::Membership, :count)
      .and not_change(GroupUser, :count)
  end

  it "revokes a blank department without changing the user status or other memberships" do
    sync = synchronize_department("Platform")
    sync.add_members!([user])
    user_entries << user_entry(" ")

    expect { service_call }.not_to change { user.reload.status }

    expect(sync.group.reload.users).not_to include(user)
    expect(team.reload.users).to include(user)
    expect(project_member.reload.roles).to contain_exactly(reader)
  end

  it "keeps a revoked user active while removing only the LDAP department" do
    sync = synchronize_department("Platform")
    sync.add_members!([user])

    expect { service_call }.not_to change { user.reload.status }

    expect(sync.group.reload.users).not_to include(user)
    expect(team.reload.users).to include(user)
  end

  it "does not duplicate groups or memberships on repeated reconciliation" do
    synchronize_department("Platform")
    user_entries << user_entry("Platform")
    expect(described_class.new(tree).call).to be_success

    expect do
      expect(described_class.new(tree).call).to be_success
    end.to not_change(Group, :count)
      .and not_change(LdapDepartments::Membership, :count)
      .and not_change(GroupUser, :count)
  end
end
