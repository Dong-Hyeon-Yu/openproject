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

class AddSeedKeyToLdapDepartmentsSynchronizedTrees < ActiveRecord::Migration[8.1]
  def up
    add_column :ldap_departments_synchronized_trees, :seed_key, :string
    add_index :ldap_departments_synchronized_trees,
              %i[ldap_auth_source_id seed_key],
              unique: true,
              name: "index_ldap_department_trees_on_source_and_seed_key"

    Setting.seed_ldap.to_h.each do |source_name, options|
      backfill_seed_key(source_name, options["department"])
    end
  end

  def down
    remove_index :ldap_departments_synchronized_trees, name: "index_ldap_department_trees_on_source_and_seed_key"
    remove_column :ldap_departments_synchronized_trees, :seed_key
  end

  private

  def backfill_seed_key(source_name, options)
    return if options.blank?

    LdapAuthSource.where(name: source_name).find_each do |ldap|
      legacy_department_trees(ldap, options).update_all(seed_key: "department")
    end
  end

  def legacy_department_trees(ldap, options)
    LdapDepartments::SynchronizedTree.where(
      ldap_auth_source: ldap,
      source_type: :user_attribute,
      name: options.fetch("name", "department"),
      base_dn: options["base"].presence || ldap.base_dn,
      user_filter_string: options["filter"].presence,
      department_name_attribute: options["attribute"],
      name_prefix: options["name_prefix"],
      sync_users: ActiveRecord::Type::Boolean.new.deserialize(options.fetch("sync_users", false)),
      seed_key: nil
    )
  end
end
