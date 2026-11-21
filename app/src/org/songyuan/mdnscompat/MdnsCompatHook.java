package org.songyuan.mdnscompat;

import android.util.Log;
import de.robv.android.xposed.IXposedHookLoadPackage;
import de.robv.android.xposed.XC_MethodHook;
import de.robv.android.xposed.XposedBridge;
import de.robv.android.xposed.callbacks.XC_LoadPackage;
import java.io.IOException;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.MulticastSocket;
import java.net.NetworkInterface;
import java.net.SocketAddress;

/**
 * Fixes MIShare 5.5.0 repeated AirDrop discovery failure when MulticastSocket joins
 * ff02::fb:5353 on xos0 without binding outbound NetworkInterface / hop limit 255.
 */
public final class MdnsCompatHook implements IXposedHookLoadPackage {
    private static final String TARGET_PKG = "com.miui.mishare.connectivity";
    private static final String TAG = "SongyuanMdnsCompat";

    @Override
    public void handleLoadPackage(XC_LoadPackage.LoadPackageParam lpparam) throws Throwable {
        if (lpparam == null || !TARGET_PKG.equals(lpparam.packageName)) {
            return;
        }
        Log.i(TAG, "Installed xos0 mDNS outbound interface fix for " + TARGET_PKG);
        XposedBridge.hookMethod(
            MulticastSocket.class.getDeclaredMethod("joinGroup", SocketAddress.class, NetworkInterface.class),
            new XC_MethodHook() {
                @Override
                protected void afterHookedMethod(MethodHookParam param) {
                    if (param.hasThrowable() || param.args == null || param.args.length < 2) {
                        return;
                    }
                    if (!(param.args[0] instanceof InetSocketAddress)
                            || !(param.args[1] instanceof NetworkInterface)) {
                        return;
                    }
                    InetSocketAddress group = (InetSocketAddress) param.args[0];
                    NetworkInterface nic = (NetworkInterface) param.args[1];
                    MulticastSocket socket = (MulticastSocket) param.thisObject;
                    if (group.getPort() != 5353
                            || socket.getLocalPort() != 5353
                            || !"xos0".equals(nic.getName())) {
                        return;
                    }
                    try {
                        if (!InetAddress.getByName("ff02::fb").equals(group.getAddress())) {
                            return;
                        }
                        socket.setNetworkInterface(nic);
                        socket.setTimeToLive(255);
                        Log.i(TAG, "Bound xos0 outbound interface + TTL=255 on ff02::fb:5353");
                    } catch (IOException e) {
                        Log.w(TAG, "Failed to bind xos0 outbound interface", e);
                    }
                }
            }
        );
    }
}
