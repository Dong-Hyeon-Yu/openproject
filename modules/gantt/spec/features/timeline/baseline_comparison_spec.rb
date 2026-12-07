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

require "spec_helper"

RSpec.describe "Gantt baseline comparison",
               :js,
               with_config: { unlocked_features: %w[baseline_comparison] } do
  let(:project) { create(:project, enabled_module_names: %i[work_package_tracking gantt]) }
  let(:user) { create(:admin, language: "en") }
  let(:timeline) { Pages::WorkPackagesTimeline.new(project) }
  let(:baseline_modal) { Components::WorkPackages::BaselineModal.new }

  it "shows the baseline and current schedules on the same rows until cleared" do
    baseline_start = Time.zone.today - 10.days
    baseline_due = baseline_start + 2.days
    changed = Timecop.travel(3.days.ago) do
      create(:work_package, project:, start_date: baseline_start, due_date: baseline_due, ignore_non_working_days: true)
    end

    WorkPackages::UpdateService.new(user:, model: changed)
                               .call(start_date: Time.zone.today, due_date: Time.zone.today + 2.days)
                               .on_failure { |result| raise result.message }
    added = create(:work_package, project:,
                                  start_date: Time.zone.today,
                                  due_date: Time.zone.today,
                                  ignore_non_working_days: true)

    login_as user
    timeline.visit!
    timeline.expect_timeline!

    changed_row = timeline.timeline_row(changed.id).container
    added_row = timeline.timeline_row(added.id).container
    expect(changed_row).to have_css(".timeline-element.bar")
    expect(changed_row).to have_no_css(".timeline-baseline-bar")

    baseline_modal.toggle_drop_modal
    baseline_modal.select_filter("yesterday")
    baseline_modal.apply

    baseline = changed_row.find(".timeline-baseline-bar[role=img]")
    expect(baseline["aria-label"]).to include(baseline_start.iso8601, baseline_due.iso8601)
    current = changed_row.find(".timeline-element.bar")
    baseline_rect = page.evaluate_script("arguments[0].getBoundingClientRect().toJSON()", baseline)
    current_rect = page.evaluate_script("arguments[0].getBoundingClientRect().toJSON()", current)
    expect(baseline_rect.fetch("left")).to be < current_rect.fetch("left")
    expect(baseline_rect.fetch("top")).to be > current_rect.fetch("bottom")
    expect(baseline_rect.fetch("width")).to eq(current_rect.fetch("width"))
    expect(added_row).to have_css(".timeline-element.bar")
    expect(added_row).to have_no_css(".timeline-baseline-bar")

    baseline_modal.toggle_drop_modal
    within("op-baseline") { click_button "Clear" }
    baseline_modal.apply

    expect(changed_row).to have_no_css(".timeline-baseline-bar")
    expect(changed_row).to have_css(".timeline-element.bar")
    expect(added_row).to have_css(".timeline-element.bar")
  end
end
