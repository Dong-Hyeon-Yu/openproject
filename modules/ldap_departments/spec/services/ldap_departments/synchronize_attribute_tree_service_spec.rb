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

RSpec.describe LdapDepartments::SynchronizeAttributeTreeService do
  subject(:service_call) { described_class.new(tree).call }

  let(:ldap_auth_source) do
    create(:ldap_auth_source,
           base_dn: "dc=example,dc=com",
           attr_login: "uid",
           filter_string: "(objectclass=person)")
  end
  let(:tree) do
    create(:ldap_synchronized_tree,
           ldap_auth_source:,
           base_dn: "dc=example,dc=com",
           source_type: :user_attribute,
           department_name_attribute: "department",
           name_prefix: "[부서] ")
  end
  let(:user_entries) { [] }

  def user_entry(uid, department:)
    entry = Net::LDAP::Entry.new("uid=#{uid},dc=example,dc=com")
    entry[:objectClass] = ["person"]
    entry[:uid] = [uid]
    entry[:department] = [department] unless department.nil?
    entry
  end

  before do
    connection = instance_double(Net::LDAP)
    allow(ldap_auth_source).to receive(:with_connection).and_yield(connection)
    allow(connection).to receive(:search) { |**_opts, &block| user_entries.each(&block) }
  end

  it "creates flat prefixed departments independently of team descriptions" do
    create(:group, lastname: "Platform")

    user_entries.push(
      user_entry("one", department: "Platform"),
      user_entry("two", department: "Search"),
      user_entry("three", department: "Platform")
    )

    expect(service_call).to be_success
    expect(Group.organizational_units.where_detail(parent_id: nil).pluck(:lastname))
      .to contain_exactly("[부서] Platform", "[부서] Search")
    expect(tree.synchronized_departments.pluck(:source_key)).to contain_exactly("platform", "search")
  end

  it "does not attach a regular team group that already has the prefixed name" do
    team = create(:group, lastname: "[부서] Platform")
    user_entries << user_entry("one", department: "Platform")

    expect { service_call }.to change(Group.organizational_units, :count).by(1)

    expect(team.reload.users).to be_empty
    expect(team.ldap_managed?).to be(false)
    expect(Group.where(lastname: "[부서] Platform").count).to eq(2)
  end

  it "skips blank department values" do
    user_entries.push(
      user_entry("one", department: nil),
      user_entry("two", department: ""),
      user_entry("three", department: " \t ")
    )

    expect(service_call).to be_success
    expect(Group.organizational_units).to be_empty
    expect(tree.synchronized_departments).to be_empty
  end

  it "folds case and surrounding whitespace into one stable department" do
    user_entries.push(
      user_entry("one", department: "Platform"),
      user_entry("two", department: " platform ")
    )

    expect(described_class.new(tree).call).to be_success
    original = Group.organizational_units.find_by!(lastname: "[부서] Platform")

    original_id = original.id
    user_entries.reverse!
    expect { described_class.new(tree).call }.not_to change(Group.organizational_units, :count)
    expect(tree.synchronized_departments.find_by!(source_key: "platform").group_id).to eq(original_id)
  end

  it "keeps Korean department names as UTF-8" do
    user_entries << user_entry("one", department: " 연구개발 ")

    expect(service_call).to be_success
    expect(Group.organizational_units.find_by(lastname: "[부서] 연구개발")).to be_present
  end

  it "removes tracked memberships before pruning a revoked department" do
    user = create(:user, ldap_auth_source:)
    team = create(:group, members: [user])
    user_entries << user_entry(user.login, department: "Platform")
    expect(described_class.new(tree).call).to be_success
    sync = tree.synchronized_departments.find_by!(source_key: "platform")
    sync.add_members!([user])

    user_entries.clear
    expect(described_class.new(tree).call).to be_success

    expect(tree.synchronized_departments.reload).to be_empty
    expect(sync.group.reload.users).not_to include(user)
    expect(team.reload.users).to include(user)
  end
end
