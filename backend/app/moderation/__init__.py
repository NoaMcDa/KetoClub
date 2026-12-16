"""Moderation (#660): the review queue every diner's contribution waits in,
the reports that send a shown one back to it, and the operator's actions on
it, each one logged.

``app.moderation.contributions`` holds the records, the repository
interface and its two implementations (the SQL store's tables and the
Firestore store's documents, D47). Nothing here imports a router.
"""
