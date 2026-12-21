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
  class SynchronizeAttributeMembersService < SynchronizeMembersService
    private

    def build_department_index
      SynchronizedDepartment
        .where(synchronized_tree_id: tree.id)
        .index_by(&:source_key)
    end

    def department_for(entry, department_by_key)
      key = tree.attribute_key(LdapAuthSource.get_attr(entry, tree.department_name_attribute))
      return if key.blank?

      department_by_key[key]
    end

    def user_search_attributes
      ldap.search_attributes | [tree.department_name_attribute]
    end
  end
end
