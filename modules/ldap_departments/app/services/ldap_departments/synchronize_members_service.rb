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

module LdapDepartments
  # Assigns the users found below a tree's base DN to the department of their immediate parent OU.
  # LDAP is authoritative: a user is moved out of any other department first, and memberships the
  # sync no longer sees are removed.
  class SynchronizeMembersService
    attr_reader :tree, :ldap

    def initialize(tree)
      @tree = tree
      @ldap = tree.ldap_auth_source
    end

    def call
      synchronize!
      ServiceResult.success
    rescue StandardError => e
      message = "[LDAP departments] Failed to synchronize members of tree '#{tree.name}': #{e.class}: #{e.message}"
      Rails.logger.error(message)
      ServiceResult.failure(message:)
    end

    def synchronize!
      department_by_dn = build_department_index
      return if department_by_dn.empty?

      desired = collect_desired_memberships(department_by_dn)
      apply(department_by_dn.values.uniq, desired)
    end

    private

    def build_department_index
      SynchronizedDepartment
        .where(synchronized_tree_id: tree.id)
        .index_by { |sync| Dn.normalize(sync.dn) }
    end

    # Returns a hash of synchronized_department_id => Set(user_id) reflecting the LDAP state.
    def collect_desired_memberships(department_by_dn)
      login_data = {}
      login_department = {}

      search_users do |entry|
        department = department_for(entry, department_by_dn)
        next unless department

        data = ldap.get_user_attributes_from_ldap_entry(entry)
        login = data[:login]
        next if login.blank?

        login_data[login] = data.except(:dn)
        login_department[login] = department
      end

      create_missing!(login_data) if tree.sync_users
      build_desired(login_data, login_department)
    end

    def department_for(entry, department_by_dn)
      parent = Dn.parent(entry.dn)
      return nil if parent.nil?

      department_by_dn[Dn.normalize(parent)]
    end

    def build_desired(login_data, login_department)
      ids_by_login = user_ids_by_login(login_data.keys)

      desired = Hash.new { |hash, key| hash[key] = Set.new }
      login_department.each do |login, department|
        user_id = ids_by_login[login.downcase]
        desired[department.id] << user_id if user_id
      end
      desired
    end

    def user_ids_by_login(logins)
      User
        .where("LOWER(login) IN (?)", logins.map(&:downcase))
        .pluck(:login, :id)
        .to_h { |login, id| [login.downcase, id] }
    end

    def search_users(&)
      ldap.with_connection do |connection|
        connection.search(base: tree.base_dn,
                          filter: tree.parsed_user_filter,
                          attributes: user_search_attributes,
                          &)
      end
    end

    def user_search_attributes
      ldap.search_attributes
    end

    # Each organizational-unit department commits independently. Attribute callers wrap this loop in
    # their own outer transaction, so the final raise restores their whole-tree atomicity.
    def apply(departments, desired)
      failures = []
      departments.each do |department|
        SynchronizedDepartment.transaction(requires_new: true) do
          remove_outdated(department, desired[department.id])
          add_new(department, desired[department.id])
          SynchronizedDepartment.reset_counters(department.id, :users, touch: true)
        end
      rescue ActiveRecord::RecordNotSaved => e
        failures << log_department_failure(department, e)
      end

      raise ActiveRecord::RecordNotSaved, failures.join("; ") if failures.any?
    end

    def log_department_failure(department, error)
      message = "Failed to update department '#{department.group.name}': #{error.message}"
      Rails.logger.error("[LDAP departments] #{message}")
      message
    end

    def remove_outdated(department, desired_ids)
      current = current_member_ids(department)
      to_remove = current - desired_ids
      department.remove_members!(to_remove.to_a) if to_remove.any?
    end

    def add_new(department, desired_ids)
      to_add = desired_ids - current_member_ids(department)
      return if to_add.empty?

      department.add_members!(to_add.to_a)
    end

    def current_member_ids(department)
      Membership.where(synchronized_department_id: department.id).pluck(:user_id).to_set
    end

    def create_missing!(login_data)
      existing = User.where(login: login_data.keys).pluck(:login).to_set(&:downcase)

      login_data.each do |login, data|
        next if existing.include?(login.downcase)

        if OpenProject::Enterprise.user_limit_reached?
          Rails.logger.error("[LDAP departments] User '#{login}' could not be created as user limit exceeded.")
          break
        end

        try_to_create(data)
      end
    end

    def try_to_create(attrs)
      # LDAP maps no custom fields, so a required one would make the sync permanently impossible.
      call = Users::CreateService
        .new(user: User.system, contract_options: { skip_custom_field_validation: true })
        .call(attrs)
      if call.success?
        Rails.logger.info("[LDAP departments] User '#{call.result.login}' created")
      else
        Rails.logger.error("[LDAP departments] User '#{call.result&.login}' could not be created: #{call.message}")
      end
    end
  end
end
