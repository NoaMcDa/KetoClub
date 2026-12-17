"""Accounts for contributors (architecture.md D50, #658).

An account exists only so a person can contribute to the shared map: tips,
ratings and suggested changes (the owner's decision of 2026-12-13, #649).
Browsing, scanning and My places need none, and nothing here is read by
any route that existed before D50.

* :mod:`app.accounts.identity` verifies a Firebase ID token and deletes a
  Firebase Auth user, behind the :class:`IdentityProvider` interface, with
  firebase-admin imported only on first use.
* :mod:`app.accounts.users` keeps one row per signed-in user: the Firebase
  uid, a nickname or none, whether contributions show as anonymous, and
  when the row was made. Never an email, a name, a photo or an install id.
* :mod:`app.accounts.dependencies` is ``require_user``, the FastAPI
  dependency every contribution route will take.
"""
