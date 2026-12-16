# Security Advisory Tracker

**Course project · December 2026** · Seneca Polytechnic

A full-stack web app for logging vendor security advisories (CVEs), triaging them by severity and status, and recording which internal systems each one affects. Anyone can browse; only signed-in users can write, and only to their own records unless they are an admin.

**AI tools helped me build this app.** I wrote the security review of it and I am still studying the code, so I only describe what I can explain.

## Stack
React 19 with Vite and React Router, Node.js 22 with Express 5, MongoDB with Mongoose. The data is fictional: 4 users, 12 systems and 32 advisories.

## Security design
- **Passwords:** bcrypt with a cost of 12.
- **Sessions:** signed JWTs that expire in one hour. Logging out saves the token ID in a revoked-token collection that the server checks on every request. The role is re-read from the database each time.
- **Access control:** the server enforces owner-or-admin rules on every change. Hidden buttons are only cosmetic.
- **Account enumeration:** login gives the same error for a wrong email or password, and a dummy password comparison keeps the response time equal.
- **Validation in three layers:** the client form, express-validator on the server (it rejects unknown fields, which blocks mass assignment such as setting `role`), and the Mongoose schema.
- **NoSQL injection:** blocked by validation and Mongoose's `sanitizeFilter`.
- **Other protections:** helmet headers, CORS limited to one origin, a 20 kB body limit and rate limits.
- **AI severity suggestion:** treats the model's output as untrusted. The shape is checked, the text is cleaned, React renders it as plain text, and it never makes a permission decision. It runs in mock mode in this project.

## Weaknesses I documented
- The token sits in localStorage, so a cross-site scripting bug could steal it. The fix is a short-lived in-memory token with an HttpOnly refresh cookie and a strict CSP.
- Rate limits are per IP and in memory. A real deployment needs Redis and per-account lockout.
- Sign-up reveals which emails are registered. Email verification would fix that.
- There is no TLS locally. A real deployment needs TLS 1.3, ideally with hybrid post-quantum key exchange.

---

<sub>Educational project with fictional data. Source code is not published here.</sub>
