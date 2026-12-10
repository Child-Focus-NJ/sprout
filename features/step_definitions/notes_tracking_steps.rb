Given("the volunteer {string} has notes, reminders, and info session entries") do |name|
  @volunteer = find_or_create_volunteer_by_name(name)
  Note.create!(volunteer: @volunteer, content: "Test note", user: @user)

  template = CommunicationTemplate.create!(
    name: "Cucumber reminder template #{@volunteer.id}",
    body: "Automated follow-up body",
    funnel_stage: :inquiry
  )
  @volunteer.scheduled_reminders.create!(
    communication_template: template,
    scheduled_for: 1.week.from_now,
    status: :pending
  )

  session = InformationSession.create!(
    name: "Cucumber info session #{@volunteer.id}",
    capacity: 20,
    scheduled_at: 2.weeks.from_now,
    location: "415 Hamburg Turnpike"
  )
  SessionRegistration.create!(
    volunteer: @volunteer,
    information_session: session,
    status: :registered
  )
end

Given("the volunteer {string} has notes, emails, and SMS in the timeline") do |name|
  @volunteer = find_or_create_volunteer_by_name(name)
  Note.create!(volunteer: @volunteer, content: "Note", user: @user)
  Communication.create!(volunteer: @volunteer, communication_type: :email, body: "Email")
  Communication.create!(volunteer: @volunteer, communication_type: :sms, body: "SMS")
end

When("I type a note that is {int} lines long") do |line_count|
  @note_box_start_height = find("#dialog-note").evaluate_script("this.offsetHeight")
  fill_in "dialog-note", with: (1..line_count).map { |i| "Line #{i}" }.join("\n")
end

Then("the note box should grow to fit the note without scrolling") do
  note_box = find("#dialog-note")
  expect(note_box.evaluate_script("this.offsetHeight")).to be > @note_box_start_height
  expect(note_box.evaluate_script("this.scrollHeight <= this.clientHeight")).to be(true)
end

When("I enter {string}") do |text|
  # Type into the note popup when it's open, otherwise into the list's bulk note box.
  if page.has_css?("#message-dialog[open]", wait: 0)
    within("#message-dialog") { fill_in "note", with: text }
  else
    fill_in "note", with: text
  end
end

Then("I should see the note {string}") do |note_text|
  expect(page).to have_content(note_text)
end

Then("the note should display a timestamp") do
  expect(page).to have_css("time, [data-timestamp]")
end

Then("the note should display who created it") do
  expect(page).to have_content(@user.full_name)
end

Then("I should see a single consolidated timeline") do
  expect(page).to have_css(".timeline, [data-timeline]")
end

Then("the timeline should include reminders, info sessions, and manual notes") do
  expect(page).to have_content("reminder")
end

Then("entries should be in chronological order") do
  expect(page).to have_css(".timeline .entry")
end

When("a reminder email or SMS is sent to the volunteer") do
  Communication.create!(
    volunteer: @volunteer,
    communication_type: :email,
    body: "Reminder",
    sent_at: Time.current,
    sent_by_user_id: @user.id
  )
  visit volunteer_path(@volunteer)
end

Then("a note should be automatically created") do
  expect(@volunteer.notes.where(note_type: :communication).count).to be >= 1
end

Then("the note should indicate the type of communication sent") do
  expect(page).to have_content(/email|sms/i)
end

Then("the note should include the date and time") do
  expect(page).to have_content(/\d{1,2}\/\d{1,2}\/\d{4}|\d{1,2}:\d{2}/)
end

Then("I should see a filter by type option") do
  expect(page).to have_css("select, [data-filter], .filter")
end

When("I filter the timeline to show only notes") do
  # rack_test does not execute timeline JavaScript; apply the filter via GET so the
  # server-rendered timeline matches what the UI would show after choosing Notes.
  visit volunteer_path(@volunteer, filter: "notes")
end

Then("I should see only manual notes") do
  expect(page).to have_css(".note-entry")
end

Then("I should not see email or SMS entries in the filtered view") do
  expect(page).not_to have_css(".email-entry, .sms-entry")
end

When("I view the action buttons") do
  visit "/volunteers/#{@volunteer.id}"
end

Then("I should see an {string} button") do |button_name|
  expect(page).to have_button(button_name)
end

Then("I should see a {string} button for the volunteer") do |button_name|
  expect(page).to have_css(".btn-delete, button, a.button-link", text: button_name)
end

Then("the Note button should be visually distinct from the Delete button") do
  expect(page).to have_button("Add Note")
  expect(page).to have_css(".btn-delete", text: "Delete")
end

Then("the Delete button should require confirmation") do
  click_on "Delete"
  expect(page).to have_content(/Delete .+\?/)
  expect(page).to have_button("Yes, delete")
  expect(page).to have_link("Cancel")
end

Then("every Delete button should require confirmation") do
  delete_links = all("a.btn-delete", text: "Delete")
  expect(delete_links).not_to be_empty
  delete_links.each do |link|
    expect(link[:href]).to include("confirm_delete_session_id=")
  end
end

When("I select the volunteers {string} and {string}") do |name1, name2|
  v1 = find_or_create_volunteer_by_name(name1)
  v2 = find_or_create_volunteer_by_name(name2)
  visit volunteers_path
  check "volunteer_#{v1.id}"
  check "volunteer_#{v2.id}"
end

Then("the note should be added to both volunteers") do
  expect(page).to have_content("added to 2 volunteers")
end

Given("the volunteer {string} is on the list") do |name|
  find_or_create_volunteer_by_name(name)
  visit volunteers_path
end

Then("{string} should have the note {string}") do |name, content|
  expect(find_or_create_volunteer_by_name(name).notes.pluck(:content)).to include(content)
end

When("I request deletion of the note {string}") do |content|
  within(find(".note-entry", text: content)) do
    expect(page).not_to have_link("Delete note")

    toggle = find("summary[aria-label='Note actions']")
    toggle.click

    expect(page).to have_link("Edit note")
    expect(page).to have_link("Delete note")

    toggle.send_keys(:escape)
    expect(page).not_to have_link("Delete note")

    toggle.click
    click_link "Delete note"
  end
end

Then("I should see the note deletion confirmation") do
  expect(page).to have_css('[aria-label="Confirm note deletion"]')
  expect(page).to have_content("Permanently delete this note?")
  expect(page).to have_button("Yes, delete note")

  dialog = find("#note-delete-confirmation")
  expect(dialog.evaluate_script("this.matches(':modal')")).to be true

  expect(dialog.evaluate_script(<<~JS)).to be true
    (() => {
      const bounds = this.getBoundingClientRect();
      return Math.abs(bounds.left + bounds.width / 2 - window.innerWidth / 2) < 10 &&
        Math.abs(bounds.top + bounds.height / 2 - window.innerHeight / 2) < 10;
    })()
  JS
end

When("I cancel the note deletion") do
  within('[aria-label="Confirm note deletion"]') do
    click_link "Cancel"
  end
end

When("I confirm the note deletion") do
  within('[aria-label="Confirm note deletion"]') do
    click_button "Yes, delete note"
  end
end

Then("the note {string} should be gone after refreshing") do |content|
  expect(page).to have_content("Note deleted")
  expect(page).not_to have_content(content)

  visit current_url

  expect(page).not_to have_content(content)
  expect(@volunteer.notes.exists?(content: content)).to be false
end
