
import os
import json
from datetime import datetime, timedelta, timezone

import firebase_admin
from firebase_admin import credentials, firestore, messaging

service_account = json.loads(os.environ["FIREBASE_SERVICE_ACCOUNT"])
cred = credentials.Certificate(service_account)
firebase_admin.initialize_app(cred)

db = firestore.client()

NOTIFIABLE_STATUSES = [
    "Accepted",
    "Preparing",
    "Out for delivery",
    "Completed",
    "Cancelled",
]


@firestore.transactional
def claim_status_notification(transaction, order_ref, status):
    snapshot = order_ref.get(transaction=transaction)

    if not snapshot.exists:
        return False

    data = snapshot.to_dict() or {}

    if data.get("status") != status:
        return False

    if data.get("customerStatusNotificationPending") is not True:
        return False

    now = datetime.now(timezone.utc)
    lock_until = data.get("customerStatusLockUntil")
    lock_status = data.get("customerStatusLock")

    if lock_until and lock_until > now and lock_status == status:
        return False

    transaction.update(order_ref, {
        "customerStatusLock": status,
        "customerStatusLockUntil": now + timedelta(minutes=5),
    })

    return True


def main():
    print("Checking pending customer notifications...")

    orders = list(
        db.collection("orders").where(
            "customerStatusNotificationPending", "==", True
        ).stream()
    )

    if not orders:
        print("No pending customer notifications.")
        return

    devices = db.collection("customerDevices").stream()

    device_map = {}

    for device in devices:
        data = device.to_dict() or {}
        phone = data.get("phone")
        token = data.get("token")

        if phone and token:
            device_map[phone] = token

    print("Customer devices found:", len(device_map))

    for order_doc in orders:
        data = order_doc.to_dict() or {}
        order_ref = order_doc.reference
        status = data.get("status")

        if status not in NOTIFIABLE_STATUSES:
            continue

        phone = data.get("phoneE164")
        token = device_map.get(phone)

        if not token:
            print("Customer device not found:", order_doc.id)
            continue

        transaction = db.transaction()

        if not claim_status_notification(
            transaction, order_ref, status
        ):
            continue

        try:
            message = messaging.Message(
                notification=messaging.Notification(
                    title="તમારા ઓર્ડરની નવી સ્થિતિ!",
                    body=f"તમારો ઓર્ડર હવે: {status}",
                ),
                data={
                    "type": "order_status_update",
                    "orderId": order_doc.id,
                    "status": status,
                },
                token=token,
            )

            response = messaging.send(message)

            order_ref.update({
                "customerNotifiedStatus": status,
                "customerStatusNotificationPending": False,
                "customerStatusLock": None,
                "customerStatusLockUntil": None,
                "customerStatusNotificationAt":
                    firestore.SERVER_TIMESTAMP,
            })

            print(
                "Notification sent:",
                order_doc.id,
                status,
                response,
            )

        except Exception as e:
            order_ref.update({
                "customerStatusLock": None,
                "customerStatusLockUntil": None,
            })

            print(
                "Notification failed:",
                order_doc.id,
                str(e),
            )


if __name__ == "__main__":
    main()

  
