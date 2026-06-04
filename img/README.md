# PawPlan emulator screenshots

Captured on 2026-06-05 with Android emulator `emulator-5554`.

- App: debug APK built with `API_BASE_URL=http://10.0.2.2:4000/api/v1`
- Backend: local API at `127.0.0.1:4000`, Docker Postgres
- Demo user: `demo@pawplan.kr`
- Scope: main pages, editor pages, bottom sheets, dropdowns, menus, date picker, snackbar, and save dialog

## Order

01. `01_system_notification_permission.png` - Android notification permission popup
02. `02_boot_loading.png` - boot loading state
03. `03_login.png` - login page
04. `04_register.png` - register page
05. `05_onboarding.png` - first dog onboarding page
06. `06_today_dashboard.png` - Today dashboard
07. `07_dog_switcher_popup.png` - dog switcher popup
08. `08_today_dashboard_with_switcher.png` - Today dashboard with switcher enabled
09. `09_today_care_plan_scrolled.png` - Today care plan section
10. `10_records_tab.png` - Records tab
11. `11_record_action_menu_popup.png` - record action menu popup
12. `12_health_log_editor.png` - health log editor page
13. `13_records_expenses_visits_scrolled.png` - Records expenses and visits section
14. `14_expense_editor.png` - expense editor page
15. `15_expense_category_dropdown_popup.png` - expense category dropdown
16. `16_records_hospital_visit_scrolled.png` - hospital visit section
17. `17_records_hospital_visit_centered.png` - hospital visit card centered
18. `18_today_before_quick_forms.png` - Today quick forms area
19. `19_medical_visit_editor.png` - medical visit editor page
20. `20_schedule_editor.png` - schedule editor page
21. `21_schedule_type_dropdown_popup.png` - schedule type dropdown
22. `22_schedule_date_picker_popup.png` - schedule date picker
23. `23_schedule_assignee_dropdown_popup.png` - schedule assignee dropdown
24. `24_schedule_priority_dropdown_popup.png` - schedule priority dropdown
25. `25_schedule_validation_snackbar.png` - schedule validation snackbar
26. `26_dog_profile_editor.png` - dog profile editor page
27. `27_health_tab.png` - Health tab
28. `28_health_condition_action_menu_popup.png` - health condition action menu
29. `29_condition_editor_sheet.png` - condition editor bottom sheet
30. `30_condition_type_dropdown_popup.png` - condition type dropdown
31. `31_condition_severity_dropdown_popup.png` - condition severity dropdown
32. `32_condition_status_dropdown_popup.png` - condition status dropdown
33. `33_medication_editor_sheet.png` - medication editor bottom sheet
34. `34_medication_editor_sheet_scrolled.png` - medication editor bottom sheet scrolled
35. `35_record_saved_dialog_popup.png` - record saved dialog
36. `36_reports_tab_top.png` - Reports tab cost forecast summary
37. `37_reports_visit_report_scrolled.png` - Reports visit report section
38. `38_reports_questions_missing_records_scrolled.png` - visit report questions and missing records
39. `39_reports_forecast_explanation.png` - forecast explanation card start
40. `40_reports_forecast_explanation_details.png` - forecast explanation details

## Notes

- The current app has no separate delete confirmation dialog after selecting `삭제`; delete is an action menu item.
- The dog switcher required a second local demo dog, so local dev DB data was expanded for capture.
- Some editor validation feedback is represented by the schedule snackbar, which uses the same app snackbar surface as other save errors.
