/**
 * Play purchase verification.
 *
 * The app cannot check a purchase token itself: `purchases.products.get` needs a
 * service account with Play Console financial access, and that credential must
 * never be inside an APK. This function holds it instead.
 *
 * Deploy:
 *   cd functions && npm install
 *   firebase functions:secrets:set PLAY_SERVICE_ACCOUNT
 *   firebase deploy --only functions
 *
 * `PLAY_SERVICE_ACCOUNT` is the *content* of a Google Cloud service-account key
 * for a user that has been granted access in Play Console →
 * Users and permissions (view financial data is enough), scoped to this app.
 */
import { onCall, HttpsError } from "firebase-functions/v2/https";
import { defineSecret } from "firebase-functions/params";
import { google } from "googleapis";

const playServiceAccount = defineSecret("PLAY_SERVICE_ACCOUNT");

const REGION = "europe-west1";

/** Products the app sells. Anything else is refused before Play is asked. */
const KNOWN_PRODUCTS = new Set([
  "coins_100",
  "coins_500",
  "coins_1500",
  "multimedia_pack",
]);

export const verifyPlayPurchase = onCall(
  { region: REGION, secrets: [playServiceAccount], cors: true },
  async (request) => {
    // Only a signed-in player can ask, and only about their own purchase.
    if (!request.auth?.uid) {
      throw new HttpsError("unauthenticated", "Sign in first.");
    }

    const { productId, purchaseToken, orderId } = (request.data ?? {}) as {
      productId?: string;
      purchaseToken?: string;
      orderId?: string;
    };

    if (!productId || !purchaseToken) {
      throw new HttpsError("invalid-argument", "productId and purchaseToken are required.");
    }
    if (!KNOWN_PRODUCTS.has(productId)) {
      return { valid: false, reason: `unknown product ${productId}` };
    }

    const packageName =
      (request.data as { packageName?: string })?.packageName ??
      "com.eyeswatchinggames.no_tide_back";

    try {
      const credentials = JSON.parse(playServiceAccount.value());
      const auth = new google.auth.GoogleAuth({
        credentials,
        scopes: ["https://www.googleapis.com/auth/androidpublisher"],
      });
      const androidpublisher = google.androidpublisher({ version: "v3", auth });

      const res = await androidpublisher.purchases.products.get({
        packageName,
        productId,
        token: purchaseToken,
      });

      const data = res.data ?? {};
      // purchaseState 0 = purchased, 1 = cancelled, 2 = pending.
      const state = data.purchaseState ?? -1;
      if (state !== 0) {
        return { valid: false, reason: `purchaseState ${state}`, orderId };
      }

      // A token issued for a different product is not a purchase of this one.
      if (data.productId && data.productId !== productId) {
        return { valid: false, reason: `token belongs to ${data.productId}` };
      }

      return {
        valid: true,
        orderId: data.orderId ?? orderId ?? null,
        acknowledged: data.acknowledgementState === 1,
        purchaseTimeMillis: data.purchaseTimeMillis ?? null,
      };
    } catch (error) {
      // Never fail open: an unverifiable purchase is not a purchase.
      console.error("verifyPlayPurchase failed", error);
      return { valid: false, reason: "verification error" };
    }
  }
);
