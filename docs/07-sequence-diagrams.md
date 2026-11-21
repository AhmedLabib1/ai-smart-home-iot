# Cross-team sequence contracts

## Manual light control (M2 ↔ M3)
```mermaid
sequenceDiagram
  participant U as Flutter user
  participant R as RTDB
  participant E as Lighting ESP32
  U->>R: create immutable manual command pending
  R-->>E: command notification
  E->>E: validate action, expiry, dedupe
  E->>E: change LED
  E->>R: publish reported telemetry
  E->>R: publish immutable terminal ACK
  R-->>U: ACK + reported state
  Note over U: Display Completed only after ACK; otherwise timeout
```

## Face verified on laptop (M1 ↔ door)
```mermaid
sequenceDiagram
  participant A as Authorized Flutter Admin
  participant P as FastAPI (laptop)
  participant W as Webcam
  participant R as RTDB
  participant D as Door ESP32
  A->>P: authenticated request to start consented verification
  P->>W: capture liveness sequence
  W-->>P: frame(s)
  P->>P: authorized person match + liveness + policy
  alt permitted (model door only)
    P->>R: trusted unlock command (source=face)
    R-->>D: pending command
    D->>D: expiry, safety, dedupe checks
    D->>R: ACK + reported state
  else denied or uncertain
    P->>R: sanitized denial event
  end
```

## STT/NLP control (M2 ↔ M1)
```mermaid
sequenceDiagram
  participant U as Flutter (text or STT)
  participant P as FastAPI NLP
  participant R as RTDB
  participant E as Target ESP32
  U->>P: ID token + normalized user text
  P->>P: classify intent, resolve device, validate role
  alt clear and authorized
    P->>R: trusted command (source=assistant)
    R-->>E: command
    E->>R: terminal ACK + reported state
    R-->>U: updated device state
  else ambiguous or unsafe
    P-->>U: clarification / confirmation / rejection
  end
```
