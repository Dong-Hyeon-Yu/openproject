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

RSpec.describe LdapDepartments::SynchronizedDepartment,
               "with real database commits",
               :aggregate_failures,
               use_transactional_fixtures: false do
  include_context "with real database commits"

  let(:user) { create(:user) }
  let(:tree) do
    create(:ldap_synchronized_tree,
           source_type: :user_attribute,
           department_name_attribute: "department",
           name_prefix: "[부서] ")
  end
  let(:department) { create(:department, lastname: "[부서] Platform") }
  let(:target_department) { create(:department, lastname: "[부서] Search") }
  let(:sync) do
    create(:ldap_synchronized_department,
           synchronized_tree: tree,
           group: department,
           dn: nil,
           source_key: "platform")
  end
  let(:target_sync) do
    create(:ldap_synchronized_department,
           synchronized_tree: tree,
           group: target_department,
           dn: nil,
           source_key: "search")
  end

  it "does not commit tracking when the department update rejects an addition" do
    sync
    untracked = create(:department, lastname: "Untracked")
    untracked.group_users.create!(user:)
    before = membership_state
    sync.users.load
    update_service = instance_spy(Groups::UpdateService)
    allow(Groups::UpdateService).to receive(:new).and_return(update_service)
    allow(update_service).to receive(:call)
      .with(remove_user_ids: [user.id])
      .and_return(ServiceResult.success)
    allow(update_service).to receive(:call)
      .with(add_user_ids: [user.id])
      .and_return(ServiceResult.failure(message: "transient addition failure"))

    expect { within_source_lock { sync.add_members!([user]) } }
      .to raise_error(ActiveRecord::RecordNotSaved, /transient addition failure/)
    expect(membership_state).to eq(before)
    expect(sync.users_count).to eq(0)
    expect(sync.users).to be_empty
  end

  it "retains tracking, group membership, and in-memory state after a failed removal" do
    sync.add_members!([user])
    before = membership_state
    before_count = sync.users_count
    sync.users.load
    update_service = instance_spy(Groups::UpdateService)
    allow(Groups::UpdateService).to receive(:new).and_return(update_service)
    allow(update_service).to receive(:call)
      .with(remove_user_ids: [user.id])
      .and_return(ServiceResult.failure(message: "transient removal failure"))

    expect { within_source_lock { sync.remove_members!([user]) } }
      .to raise_error(ActiveRecord::RecordNotSaved, /transient removal failure/)

    expect(membership_state).to eq(before)
    expect(sync.users_count).to eq(before_count)
    expect(sync.users.map(&:user_id)).to eq([user.id])
  end

  it "restores a completed removal when a later addition fails validation" do
    sync.add_members!([user])
    untracked = create(:department, lastname: "Untracked")
    untracked.group_users.create!(user:)
    target_sync
    before = membership_state
    update_service = instance_spy(Groups::UpdateService)
    allow(Groups::UpdateService).to receive(:new).and_return(update_service)
    allow(update_service).to receive(:call)
      .with(remove_user_ids: [user.id])
      .and_return(ServiceResult.success)
    allow(update_service).to receive(:call)
      .with(add_user_ids: [user.id])
      .and_return(ServiceResult.failure(message: "transient addition failure"))

    expect do
      within_source_lock do
        sync.remove_members!([user])
        target_sync.add_members!([user])
      end
    end.to raise_error(ActiveRecord::RecordNotSaved, /transient addition failure/)
    expect(membership_state).to eq(before)
  end

  it "atomically relocates every conflicting department state and retries after a transient failure" do
    other_sync, stale_sync, team = prepare_conflicting_memberships
    before = membership_state
    removal_attempts = fail_second_relocation

    expect { target_sync.add_members!([user]) }
      .to raise_error(ActiveRecord::RecordNotSaved, /second relocation failure/)
    expect(removal_attempts.size).to eq(2)
    expect(membership_state).to eq(before)

    allow(Groups::UpdateService).to receive(:new).and_call_original
    target_sync.add_members!([user])

    actual_group_ids = GroupUser.joins(:group)
      .merge(Group.organizational_units)
      .where(user:)
      .pluck(:group_id)
    expect(actual_group_ids).to contain_exactly(target_department.id)
    expect(LdapDepartments::Membership.where(user:).pluck(:synchronized_department_id))
      .to contain_exactly(target_sync.id)
    expect([sync, other_sync, stale_sync].map { |department_sync| department_sync.reload.users_count })
      .to eq([0, 0, 0])
    expect(target_sync.reload.users_count).to eq(1)
    expect(team.reload.users).to include(user)
  end

  def prepare_conflicting_memberships
    target_sync
    other_ldap = create(:ldap_auth_source, name: "Other connection")
    other_tree = create(:ldap_synchronized_tree,
                        ldap_auth_source: other_ldap,
                        source_type: :organizational_unit)
    other_sync = create(:ldap_synchronized_department,
                        synchronized_tree: other_tree,
                        group: create(:department, lastname: "Other connection"),
                        dn: "ou=Other,dc=example,dc=com")
    stale_sync = create(:ldap_synchronized_department,
                        synchronized_tree: other_tree,
                        group: create(:department, lastname: "Stale"),
                        dn: "ou=Stale,dc=example,dc=com")
    untracked = create(:department, lastname: "Untracked")
    team = create(:group, members: [user])

    [sync.group, other_sync.group, untracked].each { |group| group.group_users.create!(user:) }
    [sync, other_sync, stale_sync].each do |department_sync|
      LdapDepartments::Membership.create!(synchronized_department: department_sync, user:)
      described_class.reset_counters(department_sync.id, :users)
      department_sync.reload
    end
    [other_sync, stale_sync, team]
  end

  def fail_second_relocation
    removal_attempts = []
    original_new = Groups::UpdateService.method(:new)
    allow(Groups::UpdateService).to receive(:new) do |**args|
      update_service = original_new.call(**args)
      if args[:model].organizational_unit? && args[:model].id != target_department.id
        removal_attempts << args[:model].id
        if removal_attempts.size == 2
          allow(update_service).to receive(:call)
            .with(remove_user_ids: [user.id])
            .and_return(ServiceResult.failure(message: "second relocation failure"))
        end
      end
      update_service
    end
    removal_attempts
  end

  def within_source_lock(&)
    OpenProject::Mutex.with_advisory_lock_transaction(
      tree.ldap_auth_source,
      LdapDepartments::SynchronizationService::ATTRIBUTE_LOCK_NAME,
      &
    )
  end

  def membership_state
    {
      tracking: LdapDepartments::Membership.order(:id).pluck(:id, :synchronized_department_id, :user_id),
      groups: GroupUser.order(:id).pluck(:id, :group_id, :user_id),
      counters: described_class.order(:id).pluck(:id, :users_count)
    }
  end
end
