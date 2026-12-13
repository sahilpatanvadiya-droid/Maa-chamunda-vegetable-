import os
import json
from datetime import datetime, timedelta, timezone

import firebase_admin
from firebase_admin import credentials, firestore, messaging

service_account = json.loads(os.environ["FIREBASE_SERVICE_ACCOUNT"])

cred = credentials.Certificate(service_account)
firebase_admin.initialize_app(cred)

db = firestore.client()


def main():
    devices = db.collection("adminDevices").stream()
    tokens = [doc.to_dict().get("token") for doc in devices]
    tokens = [token for token in tokens if token]

    if not tokens:
        print("No admin devices found.")
        return

    cutoff = datetime.now(timezone.utc) - timedelta(minutes=10)

    orders = db.collection("orders").where(
        "status", "in", ["New", "Payment Pending"]
    ).stream()

    for order in orders:
        data = order.to_dict()

        if data.get("notificationSent") is True:
            continue

        created_at = data.get("createdAt")

        if not created_at or created_at < cutoff:
            continue

        message = messaging.MulticastMessage(
            notification=messaging.Notification(
                title="નવો ઓર્ડર મળ્યો!",
                body=f"ગ્રાહક: {data.get('customerName', 'Customer')} | કુલ: ₹{data.get('total', 0)}",
            ),
            tokens=tokens,
        )

        response = messaging.send_each_for_multicast(message)

        if response.success_count == len(tokens):
            order.reference.update({"notificationSent": True})
            print("Notification sent:", order.id)


if __name__ == "__main__":
    main()
