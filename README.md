# Guided Activity 3 — Firebase Authentication and Authorization

Simple Inventory (Flutter + Firebase) with admin and regular-user access.

- **Student:** Aaron Jacob B. Capulong — BSCS3A (CSE102), Elective 2: Intermediate Mobile App Development
- **Firebase project:** `capulong-flutterfirebase`
- **Firestore:** `(default)` — asia-southeast1 (Singapore), Production mode

## Contents

| Path | Description |
| --- | --- |
| `firebase_auth_activity/lib/main.dart` | The app: AuthGate, Login/Register, RoleGate, InventoryScreen |
| `firebase_auth_activity/firestore.rules` | The published Firestore security rules |
| `submission/Capulong_BSCS3A_Auth.pdf` | Testing checklist (8/8 Pass), four screenshots, reflection |
| `submission/Capulong_BSCS3A_Auth.docx` | Editable source of the report |
| `submission/evidence/screenshots/` | The four required screenshots |
| `submission/evidence/terminal/` | `flutter analyze` and `flutter test` output |

## How the access control works

- `AuthGate` listens to `authStateChanges()` and chooses Login or the signed-in screens.
- `RoleGate` reads `users/<UID>`; only the string value `admin` grants admin access, everything else is view-only.
- `InventoryScreen` shows the Add, Edit and Delete controls only for admins.
- `firestore.rules` enforces the same rules server-side: signed-in users may read `items`, only admins may write `items`, no client may write any `users/<UID>` role document, and every other path is denied.

Hiding the buttons guides the interface; the published rules enforce the access.

## Test accounts

| Account | Role document | Access |
| --- | --- | --- |
| `admin01@example.com` | `users/crQicBUznPNmWxaK41yu6lhXlBg2` → `role = admin` | ADMIN — full CRUD access |
| `user01@example.com` | `users/FAIZh9EvYWP1SbR6yD7u6c6XNom2` → `role = user` | USER — view only |

Passwords are never stored in Firestore and are not repeated in the report.
