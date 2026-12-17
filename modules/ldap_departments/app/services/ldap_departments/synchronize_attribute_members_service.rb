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
  # Assigns existing users to flat departments represented by a user attribute.
  class SynchronizeAttributeMembersService < SynchronizeMembersService
    private

    def build_department_index
      SynchronizedDepartment
        .where(synchronized_tree_id: tree.id)
        .index_by(&:source_key)
    end

    def department_for(entry, department_by_key)
      department_by_key[tree.attribute_key(LdapAuthSource.get_attr(entry, tree.department_name_attribute))]
    end

    def user_search_attributes
      ldap.search_attributes | [tree.department_name_attribute]
    end

    # Only memberships owned by an LDAP department sync may be relocated automatically.
    def relocate_from_other_departments(user_ids, keep_group_id)
      Membership.where(user_id: user_ids).includes(:synchronized_department).find_each do |membership|
        sync = membership.synchronized_department
        next if sync.group_id == keep_group_id

        sync.remove_members!([membership.user_id])
        SynchronizedDepartment.reset_counters(sync.id, :users, touch: true)
      end
    end
  end
end
