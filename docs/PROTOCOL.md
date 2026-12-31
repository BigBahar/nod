# How the iPhone app and a computer talk

The computer is a small HTTP server while it waits for an answer. The iPhone asks it once a second while the app is open. The Mac app in this repository is one such computer; anything that follows this page can use the iPhone app. `shared/Wire.swift` is the reference.

## Pairing code

`nod1#URL[,URL…]#KEY`, shown as a QR code. `URL` is where the iPhone finds the computer, without a path. `KEY` is 32 random bytes in base64url. The iPhone tries all addresses at once.

## Boxes

Every body is JSON: `{"box": "…"}`. A box is base64url (without `=`) of nonce (12 bytes), ciphertext and tag (16 bytes) of AES-256-GCM. Its key is HKDF-SHA256 of the pairing key, without salt, with the label below as info. A label is used for one kind of message only, so one cannot be replayed as another.

| Request | Label | Inside the box |
| --- | --- | --- |
| `GET /ask` | `nod ask` (answer) | The question, or `{}` without a box when nothing is asked |
| `POST /seen` | `nod seen` | The question's `id`: the iPhone shows it |
| `POST /rang` | `nod rang` | The question's `id`: the iPhone is locked and vibrated |
| `POST /answer` | `nod answer` | `{"id", "refused": true}` or `{"id", "pub", "sealed"}` |
| `POST /paired` | `nod pair` | `{"name", "key"}`: the iPhone's name and a new key |
| its answer | `nod paired` | `{"name", "passwords": [{"key", "label"}]}`, sealed with the key from the code |

A message that does not fit gets status 400, an unknown path 404. The answer to `/answer` is `{"ok": true, "home": false}`; `home` is true when the app should make way for the Home Screen.

## Question

```json
{"id": "9f…", "at": 1767225600000, "pub": "BAs…", "key": "mac", "label": "Password for My Mac",
 "title": "Claude wants to run a command as administrator", "detail": "/usr/bin/id -u", "note": "",
 "why": "See who I am", "folder": "/tmp", "warning": "…", "wrong": true}
```

`at` is the time in milliseconds. After 300 seconds neither side uses the question any more. `pub` is a P-256 public key (X9.63, base64) made for this question. `key` names the password that is wanted. `why`, `folder`, `warning` and `wrong` may be missing; `wrong` says that the last password was not accepted.

## Password

The iPhone makes its own P-256 key for each answer and sends its public half as `pub`. `sealed` is a box with the password as text. Its key is HKDF-SHA256 of the shared secret (ECDH), with the pairing key as salt and `nod password ID` as info. So a recorded answer opens nothing later, not even for someone who gets the pairing key.

## Pairing

The computer waits for `POST /paired`. The iPhone sends a new random key, and both sides use only that one from then on: the code that was on the screen opens nothing afterwards. `passwords` names the passwords that the computer may ask for, so that the person can type them ahead.
