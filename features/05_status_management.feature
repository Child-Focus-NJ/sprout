Feature: Status Management
  As a system administrator
  I want to track and update volunteer status
  So that I know where each volunteer is in the process

  Background:
    Given I am a signed-in system administrator

  Scenario: Manual status change updates volunteer and creates audit log
    Given I am on the volunteer "Jane Doe" profile page
    And the volunteer has status "Inquiry"
    When I change the status to "Application eligible"
    And I press "Update status"
    Then the volunteer should have status "Application eligible"
    And I should see a status change entry for "Inquiry" to "Application eligible"
    And the status change should include a timestamp

  Scenario: Status changes appear in the profile timeline
    Given I am on the volunteer "Jane Doe" profile page
    And the volunteer has status "Inquiry"
    When I change the status to "Application eligible"
    And I press "Update status"
    And I filter the timeline to show only status changes
    Then the timeline should only show status changes
    And I should see "Inquiry → Application eligible"

  Scenario: Status updates automatically when volunteer attends session
    Given I am on the sign-in page for session "March 2025 Info Session"
    And the volunteer "Jane Doe" is registered for this session
    When I check in the volunteer "Jane Doe"
    Then the volunteer should have status "Application eligible"
    And I should see a status change entry for "Inquiry" to "Application eligible"
    And the volunteer's first session attended date should be set

  Scenario: Status updates automatically when application is submitted
    Given I am on the volunteer "Jane Doe" profile page
    And the volunteer has status "Application sent"
    When I mark the application as submitted
    Then the volunteer should have status "Applied"
    And I should see a status change entry for "Application sent" to "Applied"
    And the volunteer's application submitted date should be set

  Scenario: Deactivated volunteer is reactivated when they inquire again
    Given I am on the volunteer "Jane Doe" profile page
    And the volunteer has status "Deactivated"
    And I am on the inquiry form page
    When I submit a valid inquiry for "jane-doe@childfocusnj.org"
    Then I should see a submission confirmation
    Given I am on the volunteer "Jane Doe" profile page
    Then the volunteer should have status "Inquiry"
    And I should see "Reactivated"
    And I should see "Deactivated → Inquiry"

  Scenario: Status options include required funnel stages
    Given I am on the volunteer "Jane Doe" profile page
    When I open the status change dropdown
    Then I should see status option "Inquiry"
    And I should see status option "Registered for info session"
    And I should see status option "Application eligible"
    And I should see status option "Application sent"
    And I should see status option "Applied"
    And I should see status option "Deactivated"

  Scenario: Volunteer profile fields are editable
    Given I am on the volunteer "Jane Doe" profile page
    When I update first name to "Janet"
    And I update last name to "Smith"
    And I update email to "janet.smith@childfocusnj.org"
    And I update phone number to "973-555-0147"
    And I press "Save contact details"
    Then I should see volunteer first name "Janet"
    And I should see volunteer last name "Smith"
    And I should see volunteer email "janet.smith@childfocusnj.org"
    And I should see volunteer phone number "973-555-0147"

  Scenario: Deactivated volunteer retains application sent date
    Given I am on the volunteer "Jane Doe" profile page
    And the volunteer has status "Application sent"
    And the volunteer was sent an application on "2026-02-21"
    When I change the status to "Deactivated"
    And I press "Update status"
    Then the volunteer should have status "Deactivated"
    And I should still see application sent date "2026-02-21"

  Scenario: System prevents duplicate application sends
    Given I am on the volunteer "Jane Doe" profile page
    And the volunteer has status "Application sent"
    And the volunteer has already received the application email
    When I attempt to send the application email again
    Then the application email should not be sent
    And I should see a message that the application was already sent
