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

module LdapDepartments
  class SynchronizeUserService
    attr_reader :user, :ldap

    def initialize(user)
      @user = user
      @ldap = user.ldap_auth_source
    end

    def call
      unless EnterpriseToken.allows_to?(:ldap_groups)
        return ServiceResult.failure(message: "[LDAP departments] Synchronization is not enabled.")
      end

      synchronize_under_lock
    rescue StandardError => e
      message = "[LDAP departments] Failed to synchronize user '#{user.login}': #{e.class}: #{e.message}"
      Rails.logger.error(message)
      ServiceResult.failure(message:)
    end

    private

    def synchronize_under_lock
      result = User.system.run_given do
        OpenProject::Mutex.with_advisory_lock_transaction(
          ldap,
          SynchronizationService::ATTRIBUTE_LOCK_NAME,
          { timeout_seconds: 0 }
        ) do
          reconcile
        end
      end
      return result if result

      message = "[LDAP departments] Skipped user '#{user.login}': department synchronization is currently running"
      Rails.logger.info(message)
      ServiceResult.failure(message:)
    end

    def reconcile
      desired = desired_departments
      remove_outdated(desired)
      add_missing(desired)
      ServiceResult.success(result: user)
    end

    def desired_departments
      ldap.ldap_departments_synchronized_trees.user_attribute.filter_map do |tree|
        value = current_department_value(tree)
        SynchronizeAttributeTreeService.new(tree).synchronize_value(value) if value.present?
      end
    end

    def current_department_value(tree)
      entry = current_entry(tree)
      LdapAuthSource.get_attr(entry, tree.department_name_attribute) if entry
    end

    def current_entry(tree)
      entries = search_current_entries(tree)
      raise "Expected one LDAP entry for #{user.login}, found #{entries.size}" if entries.size > 1

      entries.first
    end

    def search_current_entries(tree)
      entries = []
      ldap.with_connection do |connection|
        connection.search(base: tree.base_dn,
                          filter: tree.parsed_user_filter & ldap.login_filter(user.login),
                          attributes: [tree.department_name_attribute]) do |entry|
          entries << entry
        end
      end
      entries
    end

    def remove_outdated(desired)
      Membership.where(user:).includes(synchronized_department: :synchronized_tree).find_each do |membership|
        sync = membership.synchronized_department
        next if desired.include?(sync)
        next unless sync.ldap_auth_source_id == ldap.id && sync.synchronized_tree.user_attribute?

        sync.remove_members!([user.id])
        SynchronizedDepartment.reset_counters(sync.id, :users, touch: true)
      end
    end

    def add_missing(desired)
      desired.each do |sync|
        next if Membership.exists?(synchronized_department: sync, user:)

        sync.add_members!([user.id])
        SynchronizedDepartment.reset_counters(sync.id, :users, touch: true)
      end
    end
  end
end
