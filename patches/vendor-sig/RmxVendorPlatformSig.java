package com.android.server.pm;

import android.content.pm.PermissionInfo;
import android.content.pm.Signature;

import java.lang.reflect.Method;
import java.security.MessageDigest;
import java.util.Arrays;

/**
 * Image version of Sense VendorPlatformSigHooks (docs D61/D62).
 *
 * The realme vendor apps in /vendor/app (CneApp, IWlanService, CACertService,
 * TxPwrAdmin, TrustZoneAccessService, TimeService, vendor overlays) get their
 * signature permissions from being signed with the realme platform key.  The
 * ported system's platform key is Xiaomi's, so CneApp loses
 * CONNECTIVITY_USE_RESTRICTED_NETWORKS and cannot request the IMS network
 * for the IMS daemon: the IMS PDN never becomes an Android network, CneApp
 * crashes on teardown and the IMS media stack gets no net handle (video
 * calls fail).  Privileged vendor apps only get vendorPrivileged permissions,
 * so a priv-app move cannot help.
 *
 * scripts/patch_services_vendor_sig.py makes
 * AppIdPermissionPolicy.shouldGrantPermissionBySignature fall back to
 * {@link #allow}: a vendor/odm package signed with the realme platform
 * certificate counts as platform-signed for the platform's ("android")
 * signature permissions, which is what ColorOS decides for the same packages.
 *
 * Arguments are untyped (PackageState, AccessState Permission) so this class
 * builds against the public SDK; the accessors are public interface/Kotlin
 * getters of services.jar.
 */
public final class RmxVendorPlatformSig {
    // SHA-256 of the realme/Oplus platform certificate (CN=AndroidTeam, O=Oplus).
    private static final byte[] REALME_PLATFORM_CERT_SHA256 = hex(
            "fc98dae63ad39626c8c67fbe83f2f06f74932a9cd146b92cecfc6a047a904386");

    private RmxVendorPlatformSig() {
    }

    public static boolean allow(Object packageState, Object permission) {
        try {
            if (!isTrue(call(packageState, "isVendor")) && !isTrue(call(packageState, "isOdm"))) {
                return false;
            }
            Object info = call(permission, "getPermissionInfo");
            if (!(info instanceof PermissionInfo)
                    || !"android".equals(((PermissionInfo) info).packageName)) {
                return false;
            }
            Object pkg = call(packageState, "getAndroidPackage");
            Object details = pkg == null ? null : call(pkg, "getSigningDetails");
            Object signatures = details == null ? null : call(details, "getSignatures");
            if (!(signatures instanceof Signature[]) || ((Signature[]) signatures).length != 1) {
                return false;
            }
            byte[] digest = MessageDigest.getInstance("SHA-256")
                    .digest(((Signature[]) signatures)[0].toByteArray());
            return Arrays.equals(digest, REALME_PLATFORM_CERT_SHA256);
        } catch (Throwable ignored) {
            return false;
        }
    }

    private static boolean isTrue(Object value) {
        return Boolean.TRUE.equals(value);
    }

    private static Object call(Object target, String name) throws Exception {
        Method m = target.getClass().getMethod(name);
        m.setAccessible(true);
        return m.invoke(target);
    }

    private static byte[] hex(String s) {
        byte[] out = new byte[s.length() / 2];
        for (int i = 0; i < out.length; i++) {
            out[i] = (byte) Integer.parseInt(s.substring(i * 2, i * 2 + 2), 16);
        }
        return out;
    }
}
