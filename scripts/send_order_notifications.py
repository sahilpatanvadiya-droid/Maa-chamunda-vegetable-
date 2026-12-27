
import os
import json
from datetime import datetime, timedelta, timezone

import firebase_admin
from firebase_admin import credentials, firestore, messaging

service_account = json.loads(os.environ["FIREBASE_SERVICE_ACCOUNT"])

cred = credentials.Certificate(service_account)
firebase_admin.initialize_app(cred)

db = firestore.client()


@firestore.transactional
def claim_order(transaction, order_ref):
    snapshot = order_ref.get(transaction=transaction)

    if not snapshot.exists:
        return False

    data = snapshot.to_dict() or {}

    if data.get("notificationSent") is True:
        return False

    now = datetime.now(timezone.utc)
    lock_until = data.get("notificationLockUntil")

    if lock_until and lock_until > now:
        return False

    transaction.update(order_ref, {
        "notificationLockUntil": now + timedelta(minutes=5)
    })

    return True


def main():
    print("Checking eligible new orders...")

    # પહેલાં માત્ર Eligible Orders વાંચો.
    orders = list(
        db.collection("orders").where(
            "notificationEligible", "==", True
        ).stream()
    )

    eligible_orders = []

    for order in orders:
        data = order.to_dict() or {}

        if data.get("status") not in ["New", "Payment Pending"]:
            continue

        if data.get("notificationSent") is True:
            continue

        if not data.get("createdAt"):
            print("Skipping order without createdAt:", order.id)
            continue

        eligible_orders.append(order)

    # કોઈ Eligible Order ન હોય તો Admin Devices વાંચવાની જરૂર નથી.
    if not eligible_orders:
        print("No eligible new orders.")
        return

    devices = db.collection("adminDevices").stream()

    tokens = list(dict.fromkeys(
        doc.to_dict().get("token")
        for doc in devices
        if doc.to_dict().get("token")
    ))

    print("Admin devices found:", len(tokens))

    if not tokens:
        print("No admin devices found.")
        return

    for order in eligible_orders:
        data = order.to_dict() or {}
        order_ref = order.reference

        already_sent = data.get("notificationSentTokens", [])

        pending_tokens = [
            token for token in tokens
            if token not in already_sent
        ]

        if not pending_tokens:
            order_ref.update({
                "notificationSent": True,
                "notificationEligible": False,
                "notificationLockUntil": None
            })
            continue

        transaction = db.transaction()

        if not claim_order(transaction, order_ref):
            print("Order already claimed or sent:", order.id)
            continue

        try:
            message = messaging.MulticastMessage(
                notification=messaging.Notification(
                    title="નવો ઓર્ડર મળ્યો!",
                    body=(
                        f"ગ્રાહક: {data.get('customerName', 'Customer')} "
                        f"| કુલ: ₹{data.get('total', 0)}"
                    ),
                ),
                data={
                    "type": "new_order",
                    "orderId": order.id,
                },
                tokens=pending_tokens,
            )

            response = messaging.send_each_for_multicast(message)

            successful_tokens = [
                token
                for token, result in zip(
                    pending_tokens, response.responses
                )
                if result.success
            ]

            updated_tokens = set(already_sent)
            updated_tokens.update(successful_tokens)

            update_data = {
                "notificationLockUntil": None,
                "notificationAttemptAt": firestore.SERVER_TIMESTAMP,
            }

            if successful_tokens:
                update_data["notificationSentTokens"] = (
                    firestore.ArrayUnion(successful_tokens)
                )

            if all(token in updated_tokens for token in tokens):
                update_data["notificationSent"] = True
                update_data["notificationEligible"] = False

            order_ref.update(update_data)

            print(
                "Order:", order.id,
                "| Success:", response.success_count,
                "| Failure:", response.failure_count
            )

            for index, result in enumerate(response.responses):
                if not result.success:
                    failed_token = pending_tokens[index]
                    error_text = str(result.exception)

                    print("Token failed:", error_text)

                    if "NotRegistered" in error_text:
                        db.collection("adminDevices").document(
                            failed_token
                        ).delete()

                        print("Removed invalid admin device token.")

        except Exception as e:
            print("Notification error for order:", order.id, str(e))


if __name__ == "__main__":
    main()
    
    
