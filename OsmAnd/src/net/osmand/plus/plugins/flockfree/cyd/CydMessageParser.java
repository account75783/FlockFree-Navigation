package net.osmand.plus.plugins.flockfree.cyd;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

public final class CydMessageParser {

	private static final int MAX_LINE_CHARS = 16 * 1024;
	private static final String CONFIDENCE_KEY = "\"confidence\":";

	private final StringBuilder pendingLine = new StringBuilder();

	@NonNull
	public synchronized List<ParsedMessage> accept(@Nullable byte[] data) {
		if (data == null || data.length == 0) {
			return Collections.emptyList();
		}
		return accept(new String(data, StandardCharsets.UTF_8));
	}

	@NonNull
	public synchronized List<ParsedMessage> accept(@NonNull String chunk) {
		if (chunk.length() == 0) {
			return Collections.emptyList();
		}
		List<ParsedMessage> messages = new ArrayList<>();
		for (int i = 0; i < chunk.length(); i++) {
			char c = chunk.charAt(i);
			if (c == '\n') {
				addParsedLine(messages, pendingLine.toString());
				pendingLine.setLength(0);
			} else if (c != '\r') {
				if (pendingLine.length() >= MAX_LINE_CHARS) {
					pendingLine.setLength(0);
				}
				pendingLine.append(c);
			}
		}
		return messages;
	}

	public synchronized void reset() {
		pendingLine.setLength(0);
	}

	private static void addParsedLine(@NonNull List<ParsedMessage> messages, @NonNull String line) {
		String trimmed = line.trim();
		if (trimmed.length() == 0) {
			return;
		}
		messages.add(parseLine(trimmed));
	}

	@NonNull
	public static ParsedMessage parseLine(@NonNull String line) {
		String trimmed = line.trim();
		if (!trimmed.startsWith("{")) {
			return ParsedMessage.text(trimmed);
		}
		try {
			return parseJson(trimmed, new JSONObject(trimmed));
		} catch (Exception e) {
			String repaired = repairMissingConfidenceComma(trimmed);
			if (repaired != null) {
				try {
					return parseJson(trimmed, new JSONObject(repaired));
				} catch (Exception ignored) {
					// Broken in some other way too, report the original problem
				}
			}
			return ParsedMessage.malformedJson(trimmed, e.getMessage());
		}
	}

	@NonNull
	private static ParsedMessage parseJson(@NonNull String line, @NonNull JSONObject json) {
		String event = CydJsonUtils.optNonEmptyString(json, "event");
		if ("detection".equals(event)) {
			return ParsedMessage.detection(line, CydDetectionCandidate.fromJson(json));
		} else if ("pair_status".equals(event)) {
			return ParsedMessage.pairStatus(line, CydPairStatus.fromJson(json));
		}
		return ParsedMessage.json(line, event);
	}

	/**
	 * CYD-Flock-You v1.4.0 to v1.5.1 leave out the comma between "ssid" and "confidence" in every
	 * Wi-Fi detection, so the line is not valid JSON and the detection would be dropped. Quotes
	 * inside an SSID arrive escaped, so an SSID cannot be mistaken for the key.
	 */
	@Nullable
	private static String repairMissingConfidenceComma(@NonNull String line) {
		int index = line.indexOf(CONFIDENCE_KEY);
		if (index <= 0 || line.charAt(index - 1) != '"') {
			return null;
		}
		return line.substring(0, index) + ',' + line.substring(index);
	}

	public enum MessageType {
		TEXT,
		JSON,
		MALFORMED_JSON,
		PAIR_STATUS,
		DETECTION
	}

	public static final class ParsedMessage {
		@NonNull
		public final MessageType type;
		@NonNull
		public final String rawLine;
		@Nullable
		public final CydPairStatus pairStatus;
		@Nullable
		public final CydDetectionCandidate detectionCandidate;
		@Nullable
		public final String event;
		@Nullable
		public final String errorMessage;

		private ParsedMessage(@NonNull MessageType type, @NonNull String rawLine,
		                      @Nullable CydPairStatus pairStatus,
		                      @Nullable CydDetectionCandidate detectionCandidate,
		                      @Nullable String event,
		                      @Nullable String errorMessage) {
			this.type = type;
			this.rawLine = rawLine;
			this.pairStatus = pairStatus;
			this.detectionCandidate = detectionCandidate;
			this.event = event;
			this.errorMessage = errorMessage;
		}

		@NonNull
		private static ParsedMessage text(@NonNull String rawLine) {
			return new ParsedMessage(MessageType.TEXT, rawLine, null, null, null, null);
		}

		@NonNull
		private static ParsedMessage json(@NonNull String rawLine, @Nullable String event) {
			return new ParsedMessage(MessageType.JSON, rawLine, null, null, event, null);
		}

		@NonNull
		private static ParsedMessage malformedJson(@NonNull String rawLine, @Nullable String errorMessage) {
			return new ParsedMessage(MessageType.MALFORMED_JSON, rawLine, null, null, null, errorMessage);
		}

		@NonNull
		private static ParsedMessage pairStatus(@NonNull String rawLine, @NonNull CydPairStatus pairStatus) {
			return new ParsedMessage(MessageType.PAIR_STATUS, rawLine, pairStatus, null, "pair_status", null);
		}

		@NonNull
		private static ParsedMessage detection(@NonNull String rawLine,
		                                       @NonNull CydDetectionCandidate detectionCandidate) {
			return new ParsedMessage(MessageType.DETECTION, rawLine, null, detectionCandidate, "detection", null);
		}

		public boolean isJson() {
			return type != MessageType.TEXT;
		}

		public boolean isMalformedJson() {
			return type == MessageType.MALFORMED_JSON;
		}

		@NonNull
		public String getStatusText() {
			if (type == MessageType.PAIR_STATUS && pairStatus != null) {
				return pairStatus.getStatusSummary();
			}
			if (type == MessageType.DETECTION && detectionCandidate != null) {
				return detectionCandidate.getStatusSummary();
			}
			if (type == MessageType.MALFORMED_JSON) {
				return errorMessage != null ? "Malformed JSON: " + errorMessage : "Malformed JSON";
			}
			if (type == MessageType.JSON) {
				return event != null ? "Unhandled CYD event: " + event : "Unhandled CYD JSON";
			}
			return rawLine;
		}
	}
}
