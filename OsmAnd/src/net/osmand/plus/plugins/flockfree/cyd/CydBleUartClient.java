package net.osmand.plus.plugins.flockfree.cyd;

import android.annotation.SuppressLint;
import android.bluetooth.BluetoothDevice;
import android.bluetooth.BluetoothGatt;
import android.bluetooth.BluetoothGattCallback;
import android.bluetooth.BluetoothGattCharacteristic;
import android.bluetooth.BluetoothGattDescriptor;
import android.bluetooth.BluetoothGattService;
import android.bluetooth.BluetoothProfile;
import android.bluetooth.BluetoothStatusCodes;
import android.content.Context;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import net.osmand.PlatformUtil;
import net.osmand.plus.utils.AndroidUtils;

import org.apache.commons.logging.Log;

import java.nio.charset.StandardCharsets;
import java.util.ArrayDeque;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;
import java.util.Queue;
import java.util.UUID;

public final class CydBleUartClient implements AutoCloseable {

	private static final Log LOG = PlatformUtil.getLog(CydBleUartClient.class);

	public static final String DEFAULT_DEVICE_NAME_PREFIX = "CYD-Flock-You";
	public static final UUID UART_SERVICE_UUID =
			UUID.fromString("6e400001-b5a3-f393-e0a9-e50e24dcca9e");
	public static final UUID UART_RX_CHARACTERISTIC_UUID =
			UUID.fromString("6e400002-b5a3-f393-e0a9-e50e24dcca9e");
	public static final UUID UART_TX_CHARACTERISTIC_UUID =
			UUID.fromString("6e400003-b5a3-f393-e0a9-e50e24dcca9e");
	public static final UUID CLIENT_CHARACTERISTIC_CONFIG_UUID =
			UUID.fromString("00002902-0000-1000-8000-00805f9b34fb");

	private static final int REQUESTED_MTU = 247;
	private static final int DEFAULT_ATT_PAYLOAD_BYTES = 20;
	private static final long INITIAL_WRITE_DELAY_MS = 200L;
	private static final long WRITE_TIMEOUT_MS = 5_000L;
	private static final int MAX_WRITE_QUEUE_SIZE = 64;
	private static final int MAX_CONSECUTIVE_WRITE_RETRIES = 2;
	private static final int NO_LINK = 0;

	private final Handler mainHandler = new Handler(Looper.getMainLooper());
	private final Object lock = new Object();
	private final CydMessageParser parser = new CydMessageParser();
	private final Queue<byte[]> writeQueue = new ArrayDeque<>();

	@Nullable
	private Listener listener;
	@Nullable
	private BluetoothGatt bluetoothGatt;
	@Nullable
	private BluetoothGattCharacteristic rxCharacteristic;
	private int maxPayloadBytes = DEFAULT_ATT_PAYLOAD_BYTES;
	private boolean writeInProgress;
	private boolean ready;
	private boolean closed = true;
	private boolean waitingForDevice;
	private int consecutiveWriteFailures = 0;
	// Number of the current link. What a link reports reaches the listener a moment later on the
	// main thread, and must not arrive there once the link has been replaced or dropped quietly.
	private int linkId;

	public CydBleUartClient(@Nullable Listener listener) {
		this.listener = listener;
	}

	public void setListener(@Nullable Listener listener) {
		this.listener = listener;
	}

	public boolean isReady() {
		synchronized (lock) {
			return ready;
		}
	}

	@Nullable
	public String getDeviceAddress() {
		synchronized (lock) {
			return bluetoothGatt != null ? bluetoothGatt.getDevice().getAddress() : null;
		}
	}

	public boolean connect(@NonNull Context context, @NonNull BluetoothDevice device) {
		return connect(context, device, false);
	}

	/**
	 * Leaves a connection request pending with Android, which completes it as soon as the board is
	 * switched on and in range. That can take hours, costs no scanning and works while the phone
	 * sleeps, unlike a retry timer.
	 */
	public boolean connectWhenInRange(@NonNull Context context, @NonNull BluetoothDevice device) {
		return connect(context, device, true);
	}

	@SuppressLint("MissingPermission")
	private boolean connect(@NonNull Context context, @NonNull BluetoothDevice device, boolean whenInRange) {
		int link;
		if (!AndroidUtils.hasBLEPermission(context)) {
			synchronized (lock) {
				link = linkId;
			}
			emitError(link, "Missing Bluetooth permission for CYD BLE connection", null);
			return false;
		}
		synchronized (lock) {
			if (!closed) {
				closeLocked(false);
			}
			link = ++linkId;
			closed = false;
			ready = false;
			waitingForDevice = whenInRange;
			parser.reset();
			writeQueue.clear();
			writeInProgress = false;
			consecutiveWriteFailures = 0;
			maxPayloadBytes = DEFAULT_ATT_PAYLOAD_BYTES;
			rxCharacteristic = null;
			bluetoothGatt = device.connectGatt(context.getApplicationContext(), whenInRange, gattCallback,
					BluetoothDevice.TRANSPORT_LE);
			if (bluetoothGatt == null) {
				closed = true;
				emitError(link, "Unable to create CYD BLE GATT connection", null);
				return false;
			}
		}
		if (!whenInRange) {
			emitConnecting(link, device);
		}
		return true;
	}

	public boolean sendHello() {
		return sendLine("FYHELLO");
	}

	public boolean sendStatusRequest() {
		return sendLine("FYSTATUS");
	}

	public boolean sendSimulationRequest() {
		return sendLine("FYSIM");
	}

	public boolean sendGpsFix(double latitude, double longitude, float accuracyMeters,
	                          float speedMetersPerSecond, float courseDegrees,
	                          int satellites, float hdop, long unixTimeSeconds,
	                          int utcOffsetMinutes) {
		float speedKmph = speedMetersPerSecond * 3.6f;
		return sendLine(String.format(Locale.US,
				"FYGPS,%.6f,%.6f,%.1f,%.1f,%.1f,%d,%.1f,%d,%d",
				latitude, longitude, accuracyMeters, speedKmph, courseDegrees,
				satellites, hdop, unixTimeSeconds, utcOffsetMinutes));
	}

	public boolean sendGpsFix(double latitude, double longitude, float accuracyMeters,
	                          float speedMetersPerSecond, float courseDegrees,
	                          int satellites, float hdop) {
		float speedKmph = speedMetersPerSecond * 3.6f;
		return sendLine(String.format(Locale.US,
				"FYGPS,%.6f,%.6f,%.1f,%.1f,%.1f,%d,%.1f",
				latitude, longitude, accuracyMeters, speedKmph, courseDegrees,
				satellites, hdop));
	}

	public boolean sendLine(@NonNull String line) {
		String payload = line.endsWith("\n") ? line : line + "\n";
		return enqueueWrite(payload.getBytes(StandardCharsets.UTF_8));
	}

	private boolean enqueueWrite(@NonNull byte[] data) {
		synchronized (lock) {
			if (!ready || bluetoothGatt == null || rxCharacteristic == null || closed) {
				return false;
			}
			// Drop the entire queue if it's backing up — keep only the most recent data.
			// This prevents stale GPS fixes from piling up when the BLE link is slow.
			if (writeQueue.size() + 4 > MAX_WRITE_QUEUE_SIZE) {
				writeQueue.clear();
			}
			int chunkSize = Math.max(DEFAULT_ATT_PAYLOAD_BYTES, maxPayloadBytes);
			for (int offset = 0; offset < data.length; offset += chunkSize) {
				int end = Math.min(data.length, offset + chunkSize);
				writeQueue.add(Arrays.copyOfRange(data, offset, end));
			}
		}
		writeNextChunk();
		return true;
	}

	private final Runnable writeTimeoutRunnable = () -> {
		int link;
		synchronized (lock) {
			if (!writeInProgress) {
				return;
			}
			writeInProgress = false;
			writeQueue.clear();
			link = linkId;
		}
		emitError(link, "CYD BLE write timeout — no callback in " + WRITE_TIMEOUT_MS + "ms", null);
		closeLink(link);
	};

	@SuppressLint("MissingPermission")
	private void writeNextChunk() {
		BluetoothGatt gatt;
		BluetoothGattCharacteristic characteristic;
		byte[] chunk;
		int link;
		synchronized (lock) {
			if (writeInProgress || closed) {
				return;
			}
			gatt = bluetoothGatt;
			characteristic = rxCharacteristic;
			chunk = writeQueue.poll();
			if (gatt == null || characteristic == null || chunk == null) {
				return;
			}
			writeInProgress = true;
			link = linkId;
		}

		int writeType = getSupportedWriteType(characteristic);
		boolean started;
		characteristic.setWriteType(writeType);
		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
			int result = gatt.writeCharacteristic(characteristic, chunk, writeType);
			started = result == BluetoothStatusCodes.SUCCESS;
		} else {
			characteristic.setValue(chunk);
			started = gatt.writeCharacteristic(characteristic);
		}
		if (!started) {
			// Retry a few times before giving up on this chunk.
			// Only close the connection after repeated failures.
			synchronized (lock) {
				if (closed || link != linkId) {
					// The link went away during the write, and the next one keeps its own count
					return;
				}
				writeInProgress = false;
				consecutiveWriteFailures++;
			}
			if (consecutiveWriteFailures >= MAX_CONSECUTIVE_WRITE_RETRIES) {
				emitError(link, "CYD BLE write failed " + consecutiveWriteFailures + " times, closing connection", null);
				closeLink(link);
			} else {
				// Retry after a short delay
				mainHandler.postDelayed(this::writeNextChunk, 200L);
			}
		} else {
			synchronized (lock) {
				if (closed || link != linkId) {
					// No watchdog for a write on a link that is gone: it would close the next link
					return;
				}
				consecutiveWriteFailures = 0;
			}
			// Schedule a timeout watchdog in case onCharacteristicWrite never fires
			mainHandler.postDelayed(writeTimeoutRunnable, WRITE_TIMEOUT_MS);
		}
	}

	private int getSupportedWriteType(@NonNull BluetoothGattCharacteristic characteristic) {
		int properties = characteristic.getProperties();
		if ((properties & BluetoothGattCharacteristic.PROPERTY_WRITE) != 0) {
			return BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT;
		}
		if ((properties & BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE) != 0) {
			return BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE;
		}
		return BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT;
	}

	@SuppressLint("MissingPermission")
	private void enableTxNotifications(int link, @NonNull BluetoothGatt gatt,
	                                   @NonNull BluetoothGattCharacteristic txCharacteristic) {
		if (!gatt.setCharacteristicNotification(txCharacteristic, true)) {
			emitError(link, "CYD BLE TX notification setup failed", null);
			closeLink(link);
			return;
		}
		BluetoothGattDescriptor descriptor = txCharacteristic.getDescriptor(CLIENT_CHARACTERISTIC_CONFIG_UUID);
		if (descriptor == null) {
			emitError(link, "CYD BLE TX characteristic is missing CCCD", null);
			closeLink(link);
			return;
		}
		descriptor.setValue(BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE);
		if (!gatt.writeDescriptor(descriptor)) {
			emitError(link, "CYD BLE TX notification descriptor write failed", null);
			closeLink(link);
		}
	}

	private void handleNotification(@NonNull BluetoothGatt gatt, @Nullable byte[] data) {
		int link;
		List<CydMessageParser.ParsedMessage> messages;
		synchronized (lock) {
			if (gatt != bluetoothGatt) {
				return;
			}
			link = linkId;
			messages = parser.accept(data);
		}
		for (CydMessageParser.ParsedMessage message : messages) {
			emitLine(link, message.rawLine);
			if (message.type == CydMessageParser.MessageType.PAIR_STATUS && message.pairStatus != null) {
				emitPairStatus(link, message.pairStatus);
			} else if (message.type == CydMessageParser.MessageType.DETECTION
					&& message.detectionCandidate != null) {
				emitDetection(link, message.detectionCandidate);
			}
		}
	}

	@SuppressLint("MissingPermission")
	public void disconnect() {
		BluetoothGatt gatt;
		boolean wasReady;
		synchronized (lock) {
			gatt = bluetoothGatt;
			wasReady = ready;
			ready = false;
			writeQueue.clear();
			writeInProgress = false;
			parser.reset();
		}
		mainHandler.removeCallbacks(writeTimeoutRunnable);
		if (gatt != null && wasReady) {
			gatt.disconnect();
		} else {
			close();
		}
	}

	@SuppressLint("MissingPermission")
	@Override
	public void close() {
		synchronized (lock) {
			closeLocked(true);
		}
	}

	/**
	 * Drops the connection without telling the listener, for a caller that starts over by itself.
	 * Nothing that this connection has reported so far reaches the listener afterwards either.
	 */
	public void closeQuietly() {
		synchronized (lock) {
			closeLocked(false);
		}
	}

	/**
	 * Closes the link with this number and tells the listener. Does nothing if that link has been
	 * replaced already, so that a late failure of an old link cannot take the next one down.
	 */
	private void closeLink(int link) {
		synchronized (lock) {
			if (link == linkId) {
				closeLocked(true);
			}
		}
	}

	@SuppressLint("MissingPermission")
	private void closeLocked(boolean notify) {
		boolean wasClosed = closed;
		BluetoothGatt gatt = bluetoothGatt;
		bluetoothGatt = null;
		rxCharacteristic = null;
		ready = false;
		closed = true;
		waitingForDevice = false;
		writeInProgress = false;
		writeQueue.clear();
		parser.reset();
		// Otherwise the watchdog of a write that died with this link would close the next one
		mainHandler.removeCallbacks(writeTimeoutRunnable);
		if (gatt != null) {
			gatt.disconnect();
			gatt.close();
		}
		if (!notify) {
			// The caller starts over. An event of this link that is still on its way to the listener
			// would arrive after that and be taken for news about the next link.
			linkId++;
		} else if (!wasClosed || gatt != null) {
			emitDisconnected(linkId);
		}
	}

	private final BluetoothGattCallback gattCallback = new BluetoothGattCallback() {
		@SuppressLint("MissingPermission")
		@Override
		public void onConnectionStateChange(BluetoothGatt gatt, int status, int newState) {
			int link;
			boolean wasReady;
			boolean wasWaiting;
			synchronized (lock) {
				if (gatt != bluetoothGatt) {
					// Late callback of a connection that was already replaced
					return;
				}
				link = linkId;
				wasReady = ready;
				wasWaiting = waitingForDevice;
			}
			if (status == BluetoothGatt.GATT_SUCCESS && newState == BluetoothProfile.STATE_CONNECTED) {
				if (wasWaiting) {
					emitConnecting(link, gatt.getDevice());
				}
				if (!gatt.discoverServices()) {
					emitError(link, "CYD BLE service discovery could not be started", null);
					closeLink(link);
				}
				return;
			}
			if (newState == BluetoothProfile.STATE_DISCONNECTED) {
				if (wasReady || wasWaiting) {
					// The board was switched off or went out of range, which is routine
					LOG.info("CYD BLE link ended: " + status);
				} else if (status != BluetoothGatt.GATT_SUCCESS) {
					emitError(link, "CYD BLE connection failed: " + status, null);
				}
				closeLink(link);
			} else if (status != BluetoothGatt.GATT_SUCCESS) {
				emitError(link, "CYD BLE connection state failed: " + status, null);
				closeLink(link);
			}
		}

		@SuppressLint("MissingPermission")
		@Override
		public void onServicesDiscovered(BluetoothGatt gatt, int status) {
			int link = getLinkOf(gatt);
			if (link == NO_LINK) {
				return;
			}
			if (status != BluetoothGatt.GATT_SUCCESS) {
				emitError(link, "CYD BLE service discovery failed: " + status, null);
				closeLink(link);
				return;
			}
			BluetoothGattService uartService = gatt.getService(UART_SERVICE_UUID);
			if (uartService == null) {
				emitError(link, "CYD BLE UART service not found", null);
				closeLink(link);
				return;
			}
			BluetoothGattCharacteristic rx = uartService.getCharacteristic(UART_RX_CHARACTERISTIC_UUID);
			BluetoothGattCharacteristic tx = uartService.getCharacteristic(UART_TX_CHARACTERISTIC_UUID);
			if (rx == null || tx == null) {
				emitError(link, "CYD BLE UART characteristics not found", null);
				closeLink(link);
				return;
			}
			synchronized (lock) {
				if (gatt != bluetoothGatt) {
					return;
				}
				rxCharacteristic = rx;
			}
			gatt.requestConnectionPriority(BluetoothGatt.CONNECTION_PRIORITY_HIGH);
			if (!gatt.requestMtu(REQUESTED_MTU)) {
				enableTxNotifications(link, gatt, tx);
			}
		}

		@Override
		public void onMtuChanged(BluetoothGatt gatt, int mtu, int status) {
			int link;
			synchronized (lock) {
				if (gatt != bluetoothGatt) {
					return;
				}
				link = linkId;
				if (status == BluetoothGatt.GATT_SUCCESS) {
					maxPayloadBytes = Math.max(DEFAULT_ATT_PAYLOAD_BYTES, mtu - 3);
				}
			}
			BluetoothGattService uartService = gatt.getService(UART_SERVICE_UUID);
			BluetoothGattCharacteristic tx = uartService != null
					? uartService.getCharacteristic(UART_TX_CHARACTERISTIC_UUID) : null;
			if (tx != null) {
				enableTxNotifications(link, gatt, tx);
			} else {
				emitError(link, "CYD BLE UART TX characteristic not available after MTU request", null);
				closeLink(link);
			}
		}

		@Override
		public void onDescriptorWrite(BluetoothGatt gatt, BluetoothGattDescriptor descriptor, int status) {
			if (CLIENT_CHARACTERISTIC_CONFIG_UUID.equals(descriptor.getUuid())) {
				int link;
				synchronized (lock) {
					if (gatt != bluetoothGatt) {
						return;
					}
					link = linkId;
					if (status == BluetoothGatt.GATT_SUCCESS) {
						ready = true;
					}
				}
				if (status == BluetoothGatt.GATT_SUCCESS) {
					emitReady(link);
					mainHandler.postDelayed(CydBleUartClient.this::sendHello, INITIAL_WRITE_DELAY_MS);
				} else {
					emitError(link, "CYD BLE notification descriptor write failed: " + status, null);
					closeLink(link);
				}
			}
		}

		@Override
		public void onCharacteristicWrite(BluetoothGatt gatt,
		                                  BluetoothGattCharacteristic characteristic,
		                                  int status) {
			int link = getLinkOf(gatt);
			if (link == NO_LINK) {
				// The write belonged to a link that is gone, and the next one has its own writes
				return;
			}
			mainHandler.removeCallbacks(writeTimeoutRunnable);
			if (status != BluetoothGatt.GATT_SUCCESS) {
				emitError(link, "CYD BLE characteristic write failed: " + status, null);
				synchronized (lock) {
					writeInProgress = false;
				writeQueue.clear();
				consecutiveWriteFailures++;
			}
			if (consecutiveWriteFailures >= MAX_CONSECUTIVE_WRITE_RETRIES) {
				closeLink(link);
			}
			return;
		}
			synchronized (lock) {
				writeInProgress = false;
				consecutiveWriteFailures = 0;
			}
			writeNextChunk();
		}

		@Override
		public void onCharacteristicChanged(BluetoothGatt gatt,
		                                    BluetoothGattCharacteristic characteristic) {
			handleNotification(gatt, characteristic.getValue());
		}

		@Override
		public void onCharacteristicChanged(BluetoothGatt gatt,
		                                    BluetoothGattCharacteristic characteristic,
		                                    byte[] value) {
			handleNotification(gatt, value);
		}
	};

	/**
	 * @return the number of the link that this callback is about, or {@link #NO_LINK} if that link
	 * has been replaced or closed
	 */
	private int getLinkOf(@NonNull BluetoothGatt gatt) {
		synchronized (lock) {
			return gatt == bluetoothGatt ? linkId : NO_LINK;
		}
	}

	/**
	 * Hands an event to the listener on the main thread, unless its link has been replaced or
	 * dropped quietly by then. The listener has moved on in that case: told that an old link is
	 * connecting, it would wait for a link that no longer exists.
	 */
	private void emit(int link, @NonNull ListenerEvent event) {
		Listener current = listener;
		if (current != null) {
			mainHandler.post(() -> {
				synchronized (lock) {
					if (link != linkId) {
						return;
					}
				}
				event.deliverTo(current);
			});
		}
	}

	private void emitConnecting(int link, @NonNull BluetoothDevice device) {
		emit(link, current -> current.onCydConnecting(device));
	}

	private void emitReady(int link) {
		emit(link, Listener::onCydReady);
	}

	private void emitDisconnected(int link) {
		emit(link, Listener::onCydDisconnected);
	}

	private void emitLine(int link, @NonNull String line) {
		emit(link, current -> current.onCydLine(line));
	}

	private void emitPairStatus(int link, @NonNull CydPairStatus status) {
		emit(link, current -> current.onCydPairStatus(status));
	}

	private void emitDetection(int link, @NonNull CydDetectionCandidate candidate) {
		emit(link, current -> current.onCydDetection(candidate));
	}

	private void emitError(int link, @NonNull String message, @Nullable Throwable error) {
		if (error != null) {
			LOG.error(message, error);
		} else {
			LOG.error(message);
		}
		emit(link, current -> current.onCydError(message, error));
	}

	private interface ListenerEvent {
		void deliverTo(@NonNull Listener listener);
	}

	public static boolean isLikelyCydDevice(@Nullable String name) {
		return name != null && name.startsWith(DEFAULT_DEVICE_NAME_PREFIX);
	}

	public interface Listener {
		default void onCydConnecting(@NonNull BluetoothDevice device) {
		}

		default void onCydReady() {
		}

		default void onCydDisconnected() {
		}

		default void onCydLine(@NonNull String line) {
		}

		default void onCydPairStatus(@NonNull CydPairStatus status) {
		}

		default void onCydDetection(@NonNull CydDetectionCandidate candidate) {
		}

		default void onCydError(@NonNull String message, @Nullable Throwable error) {
		}
	}
}
