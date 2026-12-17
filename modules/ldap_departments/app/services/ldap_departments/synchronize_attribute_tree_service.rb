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
  class SynchronizeAttributeTreeService < SynchronizeTreeService
    def call
      OpenProject::Mutex.with_advisory_lock_transaction(ldap, SynchronizationService::ATTRIBUTE_LOCK_NAME) do
        super
      end
    end

    def synchronize!
      values = department_values
      seen = values.keys.sort.map { |key| synchronize_value(values[key]).source_key }
      prune_removed(seen)
      seen.size
    end

    def synchronize_value(value)
      key = tree.attribute_key(value)
      return if key.blank?

      lock_name = OpenProject::Mutex.advisory_lock_name("ldap_department_attribute_#{key}")
      OpenProject::Mutex.with_advisory_lock(SynchronizedDepartment, lock_name) do
        sync = tree.synchronized_departments.find_or_initialize_by(source_key: key)
        sync.ldap_auth_source = ldap
        sync.dn = nil
        assign_group(sync, value)
        sync.save!
        sync
      end
    end

    private

    def assign_group(sync, value)
      if sync.group_id
        update_name(sync.group, tree.attribute_name(value))
      else
        sync.group = find_or_create_group(tree.attribute_name(value))
      end
    end

    def department_values
      values = {}
      ldap.with_connection do |connection|
        connection.search(base: tree.base_dn,
                          filter: tree.parsed_user_filter,
                          attributes: [tree.department_name_attribute]) do |entry|
          add_department_value(values, entry)
        end
      end
      values
    end

    def add_department_value(values, entry)
      value = LdapAuthSource.get_attr(entry, tree.department_name_attribute)
      key = tree.attribute_key(value)
      values[key] ||= value.to_s.strip if key
    end

    def find_or_create_group(name)
      Group.organizational_units
        .where_detail(parent_id: nil)
        .find_by("LOWER(users.lastname) = ?", name.downcase) || create_department(name, nil)
    end

    def update_name(group, name)
      return if group.name.casecmp?(name)

      update_department(group, name, nil)
    end

    def prune_removed(seen)
      tree.synchronized_departments.find_each do |sync|
        next if seen.include?(sync.source_key)

        sync.remove_members!(sync.users.pluck(:user_id))
        sync.destroy!
      end
    end
  end
end
