# LaundryQ

**A Digital Queue Management System for Shared Laundry Facilities Using IoT**

## What is it?

LaundryQ is a mobile app (Flutter + Firebase) with a small IoT device (ESP32) that manages queues for shared laundry machines. Users join a queue from their phone, get notified when it's their turn, and scan a QR code at the machine to unlock it. A current sensor detects automatically when the cycle starts and ends.

## Why does it exist?

Shared laundry rooms usually rely on baskets to hold a place in line. This causes confusion, queue-cutting and wasted trips to check if a machine is free. Existing laundry apps only show machine status or handle payment. They don't manage a queue, and they can't stop someone from skipping the line.

LaundryQ fixes this by combining a digital first-in-first-out queue with physical access control, so the person whose turn it is gets the machine.

## How it works

1. **Find a machine.** The user searches for a laundromat and sees each machine's live status: Available, Reserved, In Use or Disabled.
2. **Join the queue.** The user joins the queue for a machine and sees their position and estimated waiting time. They can cancel at any time.
3. **Get notified.** When it's their turn, the app sends a push notification. They have 5 minutes to get to the machine. If they skip or don't respond, they move back and the next person is notified.
4. **Scan to unlock.** At the machine, the user scans its QR code in the app. The app checks that it's the right machine and the right person, then sends an unlock signal through Firebase. The ESP32 receives it within about a second and releases the relay, so the START button works only for that user.
5. **Choose cycle time and start.** The user picks the cycle time, pays using the machine's normal payment method (unchanged) and presses START.
6. **Automatic tracking.** The ACS712 current sensor detects the machine drawing current, so the app marks it In Use and shows the remaining time. When the current drops, the cycle is finished and the user gets a notification. The sensor decides when the cycle starts and ends, not the user.
7. **Next in line.** The machine is freed and the next person in the queue is notified.

**If Wi-Fi or power is lost:** the relay stays Normally Closed (fail-open), so the START button keeps working and the machine can be used manually. The queue is paused until the connection returns.

## Who uses it?

- **User:** searches laundromats, joins queues, flags faulty machines, reports wrong information.
- **Laundry Manager:** registers and manages one or more laundromats, disables faulty machines, handles reports.
- **Administrator:** approves or rejects laundromat and manager registrations.


## About

Final Year Project by Faten Fatehah binti Salim, Faculty of Computing, Universiti Malaysia Pahang Al-Sultan Abdullah.