import android.accessibilityservice.AccessibilityServiceInfo;
import android.app.ActivityOptions;
import android.content.ComponentName;
import android.content.Intent;
import android.graphics.Rect;
import android.os.Bundle;
import android.os.IBinder;
import java.lang.reflect.Method;
import java.util.List;

/**
 * DroidDesk: opens Termux as a small window (left top right bottom) or, without numbers, full screen again.
 * With "keys PACKAGE" it only prints whether the accessibility service of that app is on.
 */
public class TermuxWindow {
    static void keys(String app) throws Exception {
        IBinder b = (IBinder) Class.forName("android.os.ServiceManager").getMethod("getService", String.class).invoke(null, "accessibility");
        Object service = Class.forName("android.view.accessibility.IAccessibilityManager$Stub").getMethod("asInterface", IBinder.class).invoke(null, b);
        for (Method m : Class.forName("android.view.accessibility.IAccessibilityManager").getMethods()) {
            if (!m.getName().equals("getEnabledAccessibilityServiceList"))
                continue;
            Object list = m.invoke(service, -1, 0);
            if (!(list instanceof List))
                list = list.getClass().getMethod("getList").invoke(list);
            for (Object i : (List<?>) list)
                if (((AccessibilityServiceInfo) i).getId().startsWith(app + "/")) {
                    System.out.println("keys on");
                    return;
                }
            System.out.println("keys off");
            return;
        }
    }

    public static void main(String[] a) throws Exception {
        if (a.length == 2 && a[0].equals("keys")) {
            keys(a[1]);
            return;
        }
        ActivityOptions o = ActivityOptions.makeBasic();
        ActivityOptions.class.getMethod("setLaunchWindowingMode", int.class).invoke(o, a.length == 4 ? 5 : 1);
        if (a.length == 4)
            o.setLaunchBounds(new Rect(Integer.parseInt(a[0]), Integer.parseInt(a[1]), Integer.parseInt(a[2]), Integer.parseInt(a[3])));
        Intent i = new Intent(Intent.ACTION_MAIN).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            .setComponent(new ComponentName("com.termux", "com.termux.app.TermuxActivity"));
        Object service = Class.forName("android.app.ActivityTaskManager").getMethod("getService").invoke(null);
        // Android keeps the shape of a task that exists. Termux's sessions live in its service, not in this window.
        Class<?> api = Class.forName("android.app.IActivityTaskManager");
        for (Object task : (List<?>) api.getMethod("getAppTasks", String.class).invoke(service, "com.termux")) {
            Object t = Class.forName("android.app.IAppTask$Stub").getMethod("asInterface", IBinder.class).invoke(null, task);
            Class.forName("android.app.IAppTask").getMethod("finishAndRemoveTask").invoke(t);
        }
        Thread.sleep(300);
        for (Method m : api.getMethods()) {
            if (!m.getName().equals("startActivity"))
                continue;
            Class<?>[] t = m.getParameterTypes();
            Object[] v = new Object[t.length];
            boolean named = false;
            for (int n = 0; n < t.length; n++) {
                if (t[n] == int.class) v[n] = 0;
                else if (t[n] == boolean.class) v[n] = false;
                else if (t[n] == Intent.class) v[n] = i;
                else if (t[n] == Bundle.class) v[n] = o.toBundle();
                else if (t[n] == String.class && !named) { v[n] = "com.termux"; named = true; }
            }
            System.out.println("result " + m.invoke(service, v));
            return;
        }
        System.exit(2);
    }
}
