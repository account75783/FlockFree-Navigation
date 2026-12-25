package net.osmand.plus.plugins.flockfree.cyd;

import android.Manifest;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.bluetooth.BluetoothAdapter;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.os.Binder;
import android.os.Build;
import android.os.IBinder;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import androidx.core.app.NotificationCompat;

import net.osmand.PlatformUtil;
import net.osmand.plus.OsmAndLocationProvider;
import net.osmand.plus.OsmandApplication;
import net.osmand.plus.R;
import net.osmand.plus.activities.MapActivity;
import net.osmand.plus.plugins.PluginsHelper;
import net.osmand.plus.plugins.flockfree.FlockFreePlugin;
import net.osmand.plus.utils.AndroidUtils;

import org.apache.commons.logging.Log;

/**
 * Foreground service that keeps the CYD BLE path and its GPS feed alive when the app goes to
 * background.
 * <p>
 * The plugin owns the shared {@link CydHardwareManager}. This service keeps a foreground
 * lifetime around that manager and can restart scanning when CYD BLE remains enabled and
 * runtime Bluetooth permissions are already granted.
 * <p>
 * The foreground notification is low-priority and silent, simply indicating that FlockFree
 * hardware monitoring is active.
 */
public class CydBleService extends Service {

	private static final Log LOG = PlatformUtil.getLog(CydBleService.class);

	public static final String CHANNEL_ID = "flockfree_cyd_service";
	public static final int NOTIFICATION_ID = 200;
	// Not the service's own notification, which Android removes together with the service
	private static final int STOPPED_NOTIFICATION_ID = 201;
	private static final String EXTRA_ACTION = "action";
	private static final String ACTION_START = "start";
	private static final String ACTION_STOP = "stop";

	private final CydBleServiceBinder binder = new CydBleServiceBinder();
	@Nullable
	private OsmandApplication app;
	@Nullable
	private CydHardwareManager hardwareManager;
	private boolean started;
	private boolean backgroundGpsAllowed;
	private boolean restartedByAndroid;

	private final BroadcastReceiver bluetoothStateReceiver = new BroadcastReceiver() {
		@Override
		public void onReceive(Context context, Intent intent) {
			int state = intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR);
			if (state == BluetoothAdapter.STATE_ON) {
				maybeStartBackgroundScan();
			} else if (state == BluetoothAdapter.STATE_TURNING_OFF) {
				FlockFreePlugin plugin = PluginsHelper.getPlugin(FlockFreePlugin.class);
				if (plugin != null && plugin.CYD_BLE_ENABLED.get()) {
					getHardwareManager().onBluetoothTurnedOff();
				}
			}
		}
	};

	public class CydBleServiceBinder extends Binder {
		@NonNull
		public CydBleService getService() {
			return CydBleService.this;
		}
	}

	@Override
	public void onCreate() {
		super.onCreate();
		app = (OsmandApplication) getApplication();
		createNotificationChannel();
		// Exported because the Bluetooth app sends this, not the system itself. Only the system
		// may use this action, so other apps cannot fake it.
		AndroidUtils.registerBroadcastReceiver(this, BluetoothAdapter.ACTION_STATE_CHANGED,
				bluetoothStateReceiver, true);
	}

	@Override
	public int onStartCommand(@Nullable Intent intent, int flags, int startId) {
		// Android passes no intent when it brings the service back after killing the app
		restartedByAndroid = intent == null;
		String action = intent != null ? intent.getStringExtra(EXTRA_ACTION) : ACTION_START;
		if (ACTION_STOP.equals(action)) {
			cancelStoppedNotification();
			stopSelf();
			return START_NOT_STICKY;
		}
		if (started) {
			if (!backgroundGpsAllowed && enterForegroundWithGps()) {
				// Started without GPS earlier: no location permission yet, or restarted by Android.
				// A GPS request from that time may be dead.
				restartPhoneGps();
			}
			maybeStartBackgroundScan();
			return START_STICKY;
		}
		started = true;
		try {
			if (!enterForegroundWithGps()) {
				Notification notification = buildNotification();
				if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
					startForeground(NOTIFICATION_ID, notification,
							ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE);
				} else {
					startForeground(NOTIFICATION_ID, notification);
				}
			}
		} catch (Exception e) {
			LOG.error("Failed to start CydBleService foreground", e);
			started = false;
			if (restartedByAndroid) {
				// Android 12 and later let a service that they restarted run in the foreground only
				// if the app is exempt from battery optimization. Without the service the CYD
				// stays disconnected until FlockFree is opened, and nothing else would say so.
				showStoppedNotification();
			}
			stopSelf();
			return START_NOT_STICKY;
		}
		cancelStoppedNotification();
		maybeStartBackgroundScan();
		return START_STICKY;
	}

	/**
	 * Android stops GPS for an app that is not visible unless its foreground service has the
	 * "location" type, and only if the app was visible when it asked for the service. After Android
	 * restarts the service by itself, GPS also needs the "Allow all the time" permission. Without it
	 * Android 14 and later refuse the "location" type, and earlier versions accept it but send no
	 * positions. So the service then runs without that type and its notification asks for help.
	 */
	private boolean enterForegroundWithGps() {
		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q
				|| !OsmAndLocationProvider.isLocationPermissionAvailable(this)) {
			return false;
		}
		if (restartedByAndroid && !AndroidUtils.hasPermission(this,
				Manifest.permission.ACCESS_BACKGROUND_LOCATION)) {
			return false;
		}
		backgroundGpsAllowed = true;
		try {
			startForeground(NOTIFICATION_ID, buildNotification(),
					ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
							| ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION);
		} catch (Exception e) {
			backgroundGpsAllowed = false;
			LOG.warn("CYD service continues without background GPS", e);
		}
		return backgroundGpsAllowed;
	}

	@Nullable
	@Override
	public IBinder onBind(@NonNull Intent intent) {
		return binder;
	}

	@Override
	public void onDestroy() {
		unregisterReceiver(bluetoothStateReceiver);
		stopForeground(STOP_FOREGROUND_REMOVE);
		started = false;
		backgroundGpsAllowed = false;
		hardwareManager = null;
		app = null;
		super.onDestroy();
	}

	@NonNull
	public CydHardwareManager getHardwareManager() {
		OsmandApplication currentApp = app;
		if (currentApp == null) {
			currentApp = (OsmandApplication) getApplication();
			app = currentApp;
		}
		if (hardwareManager == null && currentApp != null) {
			FlockFreePlugin plugin = PluginsHelper.getPlugin(FlockFreePlugin.class);
			if (plugin != null) {
				hardwareManager = plugin.getCydHardwareManager();
			} else {
				hardwareManager = new CydHardwareManager(currentApp);
			}
		}
		if (hardwareManager == null) {
			throw new IllegalStateException("CydBleService: unable to obtain CydHardwareManager");
		}
		return hardwareManager;
	}

	public boolean isStarted() {
		return started;
	}

	private void restartPhoneGps() {
		FlockFreePlugin plugin = PluginsHelper.getPlugin(FlockFreePlugin.class);
		if (plugin != null && plugin.CYD_BLE_ENABLED.get()) {
			getHardwareManager().restartPhoneGps();
		}
	}

	private void maybeStartBackgroundScan() {
		FlockFreePlugin plugin = PluginsHelper.getPlugin(FlockFreePlugin.class);
		if (plugin == null || !plugin.CYD_BLE_ENABLED.get()) {
			return;
		}
		CydHardwareManager manager = getHardwareManager();
		manager.ensurePhoneGps();
		CydHardwareManager.State state = manager.getState();
		if (state == CydHardwareManager.State.IDLE || state == CydHardwareManager.State.ERROR) {
			manager.startScanAndConnectFromService(this);
		}
	}

	private Notification buildNotification() {
		return buildNotification(R.string.flockfree_cyd_service_notification_title,
				restartedByAndroid && !backgroundGpsAllowed
						? R.string.flockfree_cyd_service_notification_no_gps
						: R.string.flockfree_cyd_service_notification_text,
				true);
	}

	private Notification buildNotification(int titleId, int textId, boolean serviceRunning) {
		OsmandApplication currentApp = app != null ? app : (OsmandApplication) getApplication();
		String text = currentApp.getString(textId);
		Intent contentIntent = new Intent(currentApp, MapActivity.class);
		contentIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
		PendingIntent pendingIntent = PendingIntent.getActivity(currentApp, 0, contentIntent,
				PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
		return new NotificationCompat.Builder(currentApp, CHANNEL_ID)
				.setContentTitle(currentApp.getString(titleId))
				.setContentText(text)
				// Shows all of a text that is longer than one line
				.setStyle(new NotificationCompat.BigTextStyle().bigText(text))
				.setSmallIcon(R.drawable.ic_action_bluetooth)
				.setOngoing(serviceRunning)
				.setAutoCancel(!serviceRunning)
				.setPriority(NotificationCompat.PRIORITY_LOW)
				.setCategory(serviceRunning
						? NotificationCompat.CATEGORY_SERVICE : NotificationCompat.CATEGORY_ERROR)
				.setContentIntent(pendingIntent)
				.build();
	}

	/**
	 * Says that the CYD is no longer connected and how to get it back. Tapping it opens FlockFree,
	 * which starts the service again.
	 */
	private void showStoppedNotification() {
		NotificationManager manager = (NotificationManager) getSystemService(Context.NOTIFICATION_SERVICE);
		if (manager == null) {
			return;
		}
		try {
			manager.notify(STOPPED_NOTIFICATION_ID, buildNotification(
					R.string.flockfree_cyd_service_stopped_title,
					R.string.flockfree_cyd_service_stopped_text, false));
		} catch (RuntimeException e) {
			LOG.warn("CYD stopped notification could not be shown", e);
		}
	}

	private void cancelStoppedNotification() {
		NotificationManager manager = (NotificationManager) getSystemService(Context.NOTIFICATION_SERVICE);
		if (manager != null) {
			manager.cancel(STOPPED_NOTIFICATION_ID);
		}
	}

	private void createNotificationChannel() {
		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
			OsmandApplication currentApp = app != null ? app : (OsmandApplication) getApplication();
			if (currentApp == null) return;
			NotificationChannel channel = new NotificationChannel(
					CHANNEL_ID,
					currentApp.getString(R.string.flockfree_cyd_service_channel_name),
					NotificationManager.IMPORTANCE_LOW);
			channel.setDescription(currentApp.getString(R.string.flockfree_cyd_service_channel_desc));
			NotificationManager manager = (NotificationManager) currentApp
					.getSystemService(Context.NOTIFICATION_SERVICE);
			if (manager != null) {
				manager.createNotificationChannel(channel);
			}
		}
	}

	public static void start(@NonNull Context context) {
		Intent intent = new Intent(context, CydBleService.class);
		intent.putExtra(EXTRA_ACTION, ACTION_START);
		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
			// Android 14+ restricts foreground service starts to when the app is in a
			// foreground state. If the activity isn't fully resumed yet, the system
			// throws ForegroundServiceStartNotAllowedException. Guard with a try/catch
			// and fall back to a plain startService (the service's onStartCommand
			// already has its own try/catch around startForeground()).
			try {
				context.startForegroundService(intent);
			} catch (Exception e) {
				LOG.warn("Foreground service start not allowed, trying background start", e);
				try {
					context.startService(intent);
				} catch (Exception ex) {
					LOG.error("Failed to start CydBleService", ex);
				}
			}
		} else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
			context.startForegroundService(intent);
		} else {
			context.startService(intent);
		}
	}

	public static void stop(@NonNull Context context) {
		Intent intent = new Intent(context, CydBleService.class);
		intent.putExtra(EXTRA_ACTION, ACTION_STOP);
		context.startService(intent);
	}
}
