package de.robv.android.xposed;

public abstract class XC_MethodHook {
    public static final class MethodHookParam {
        public Object thisObject;
        public Object[] args;

        public boolean hasThrowable() {
            return false;
        }
    }

    protected void afterHookedMethod(MethodHookParam param) throws Throwable {
    }
}
