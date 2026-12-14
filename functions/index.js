
const { onCall, HttpsError } = require("firebase-functions/v2/https");
const { onDocumentCreated } = require("firebase-functions/v2/firestore");
const { initializeApp } = require("firebase-admin/app");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const { getMessaging } = require("firebase-admin/messaging");
const { logger } = require("firebase-functions");
const crypto = require("crypto");

initializeApp();

const db = getFirestore();
const REGION = "asia-south1";

// 1. Register mobile FCM token
exports.registerDeviceToken = onCall(
  { region: REGION },
  async (request) => {
    const token = request.data?.token;
    const platform = request.data?.platform || "android";

    if (
      typeof token !== "string" ||
      token.length < 50 ||
      token.length > 4096
    ) {
      throw new HttpsError("invalid-argument", "Invalid FCM token.");
    }

    if (platform !== "android") {
      throw new HttpsError("invalid-argument", "Unsupported platform.");
    }

    const tokenId = crypto
      .createHash("sha256")
      .update(token)
      .digest("hex");

    await db.collection("deviceTokens").doc(tokenId).set({
      token: token,
      platform: platform,
      active: true,
      updatedAt: FieldValue.serverTimestamp(),
      appName: "Share Safer AI"
    }, { merge: true });

    logger.info("Device token registered", { tokenId });

    return {
      success: true,
      message: "Device registered successfully"
    };
  }
);

// 2. Send notifications to registered devices
exports.sendAdminNotification = onDocumentCreated(
  {
    document: "adminNotifications/{notificationId}",
    region: REGION
  },
  async (event) => {
    const data = event.data?.data();

    if (!data) {
      logger.warn("Notification document is empty");
      return;
    }

    const title = String(data.title || "").trim();
    const body = String(data.body || "").trim();

    if (!title || !body) {
      logger.warn("Notification title or body missing");
      return;
    }

    const tokenSnapshot = await db
      .collection("deviceTokens")
      .where("active", "==", true)
      .get();

    if (tokenSnapshot.empty) {
      logger.warn("No registered devices found");
      return;
    }

    const devices = tokenSnapshot.docs;

    for (let i = 0; i < devices.length; i += 500) {
      const batch = devices.slice(i, i + 500);

      const tokens = batch.map(doc => doc.data().token);

      const response = await getMessaging().sendEachForMulticast({
        tokens: tokens,
        notification: {
          title: title,
          body: body
        },
        android: {
          priority: "high",
          notification: {
            channelId: "share_safer_channel",
            sound: "default"
          }
        },
        data: {
          type: String(data.type || "general"),
          source: "share_safer_ai"
        }
      });

      const deletePromises = [];

      response.responses.forEach((result, index) => {
        if (!result.success) {
          const code = result.error?.code;

          if (
            code === "messaging/invalid-registration-token" ||
            code === "messaging/registration-token-not-registered"
          ) {
            deletePromises.push(batch[index].ref.delete());
          }

          logger.error("Notification delivery failed", {
            code: code || "unknown"
          });
        }
      });

      await Promise.all(deletePromises);

      logger.info("Notification batch completed", {
        successCount: response.successCount,
        failureCount: response.failureCount
      });
    }
  }
);

exports.backendStatus = onCall(
  { region: REGION },
  async () => {
    return {
      success: true,
      backend: "Share Safer AI",
      status: "running"
    };
  }
);
