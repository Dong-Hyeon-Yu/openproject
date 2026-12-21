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

require "net/ldap"
require "net/ldap/dn"

module LdapDepartments
  # Maps a single LDAP organizational unit (by DN, optionally keyed by a stable GUID) onto an
  # OpenProject department (a Group with organizational_unit: true).
  class SynchronizedDepartment < ApplicationRecord
    belongs_to :synchronized_tree,
               class_name: "::LdapDepartments::SynchronizedTree"

    belongs_to :ldap_auth_source

    belongs_to :group

    # Dropping the mapping only removes the tracking records, not the actual group memberships.
    has_many :users,
             class_name: "::LdapDepartments::Membership",
             inverse_of: :synchronized_department,
             dependent: :delete_all

    validates :dn, presence: true, if: -> { synchronized_tree&.organizational_unit? }
    validates :source_key, presence: true, if: -> { synchronized_tree&.user_attribute? }
    validates :group, presence: true
    validates :ldap_auth_source, presence: true

    ##
    # Add users to exactly one department by relocating any conflicting organizational-unit state.
    # Actual memberships, sync tracking, and counters share the same savepoint.
    #
    # @param new_users [Array<User> | Array<Integer>]
    def add_members!(new_users)
      return if new_users.empty?

      user_ids = new_users.map { |user| user_id(user) }
      self.class.transaction(requires_new: true) do
        relocate_from_other_departments(user_ids)
        add_members_to_group(user_ids)

        memberships = user_ids.map { |user_id| { synchronized_department_id: id, user_id: } }
        ::LdapDepartments::Membership.insert_all memberships, unique_by: %i[user_id synchronized_department_id]
        self.class.reset_counters(id, :users, touch: true)
      end
    end

    ##
    # Remove a set of users from this department and drop their sync membership.
    #
    # @param users_to_remove [Array<User> | Array<Integer>]
    def remove_members!(users_to_remove)
      return if users_to_remove.empty?

      user_ids = users_to_remove.map { |user| user_id(user) }

      self.class.transaction(requires_new: true) do
        remove_members_from_group(user_ids)
        users.where(user_id: user_ids).delete_all
        self.class.reset_counters(id, :users, touch: true)
      end
    end

    private

    def relocate_from_other_departments(user_ids)
      conflicting_departments(user_ids).each do |other_group|
        remove_members_from_group(user_ids, other_group)
      end

      memberships_to_remove = conflicting_memberships(user_ids)
      sync_ids = memberships_to_remove.distinct.pluck(:synchronized_department_id)
      memberships_to_remove.delete_all
      sync_ids.each { |sync_id| self.class.reset_counters(sync_id, :users, touch: true) }
    end

    def conflicting_departments(user_ids)
      other_memberships = GroupUser
        .joins(:group)
        .merge(Group.organizational_units)
        .where(user_id: user_ids)
        .where.not(group_id:)
      Group.organizational_units.where(id: other_memberships.select(:group_id)).order(:id)
    end

    def conflicting_memberships(user_ids)
      Membership
        .joins(:synchronized_department)
        .where(user_id: user_ids)
        .where.not(SynchronizedDepartment.arel_table[:group_id].eq(group_id))
    end

    def user_id(user)
      case user
      when Integer
        user
      when User
        user.id
      else
        raise ArgumentError, "Expected User or User ID (Integer) but got #{user}"
      end
    end

    # rubocop:disable Metrics/AbcSize
    def add_members_to_group(user_ids)
      call = Groups::UpdateService
        .new(user: User.system, model: group, contract_class: Groups::SyncUpdateContract)
        .call(add_user_ids: user_ids)

      call.on_success do
        Rails.logger.debug { "[LDAP departments] Added users #{user_ids} to #{group.name}" }
      end

      call.on_failure do
        Rails.logger.error "[LDAP departments] Failed to add users #{user_ids} to #{group.name}: #{call.message}"
        raise ActiveRecord::RecordNotSaved, call.message
      end
    end

    def remove_members_from_group(user_ids, from_group = group)
      call = Groups::UpdateService
        .new(user: User.system, model: from_group, contract_class: Groups::SyncUpdateContract)
        .call(remove_user_ids: user_ids)

      call.on_success do
        Rails.logger.debug { "[LDAP departments] Removed users #{user_ids} from #{from_group.name}" }
      end

      call.on_failure do
        Rails.logger.error(
          "[LDAP departments] Failed to remove users #{user_ids} from #{from_group.name}: #{call.message}"
        )
        raise ActiveRecord::RecordNotSaved, call.message
      end
    end
    # rubocop:enable Metrics/AbcSize
  end
end
