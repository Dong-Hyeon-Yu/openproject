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

RSpec.describe LdapDepartments::SynchronizationService, "OU to attribute source switch" do
  let(:ldap) do
    create(:ldap_auth_source,
           base_dn: "dc=example,dc=com",
           attr_login: "uid",
           filter_string: "(objectClass=person)")
  end
  let(:tree) { create(:ldap_synchronized_tree, ldap_auth_source: ldap, base_dn: "dc=example,dc=com") }
  let(:user) { create(:user, login: "jdoe", ldap_auth_source: ldap) }
  let(:old_parent) { create(:department, lastname: "Old parent") }
  let(:old_group) { create(:department, lastname: "Old department", parent: old_parent) }
  let(:old_sync) do
    create(:ldap_synchronized_department,
           synchronized_tree: tree,
           ldap_auth_source: ldap,
           group: old_group,
           dn: "ou=Old department,ou=Old parent,dc=example,dc=com")
  end
  let(:team) { create(:group, members: [user]) }
  let(:team_filter) { create(:ldap_synchronized_filter, ldap_auth_source: ldap, base_dn: "ou=teams,dc=example,dc=com") }
  let(:reader) { Role.find_by(name: "Reader") || create(:project_role, name: "Reader", permissions: [:view_project]) }
  let(:member) { create(:member, principal: user, project: create(:project), roles: [reader]) }

  before do
    old_sync.add_members!([user])
    team
    team_filter
    member
    connection = instance_double(Net::LDAP)
    entry = Net::LDAP::Entry.new("uid=jdoe,dc=example,dc=com")
    entry[:uid] = ["jdoe"]
    entry[:givenName] = ["Given"]
    entry[:sn] = ["Surname"]
    entry[:mail] = ["jdoe@example.com"]
    entry[:department] = ["Fresh"]
    allow(ldap).to receive(:with_connection).and_yield(connection)
    allow(connection).to receive(:search) { |**_options, &block| block.call(entry) }
    tree.update!(source_type: :user_attribute, department_name_attribute: "department", name_prefix: "[부서] ")
  end

  it "reconciles old OU mappings while retaining teams and Reader" do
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
