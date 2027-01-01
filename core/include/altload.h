// Pairing host forked from idevice's ffi/src/pairable_host.rs with the mDNS advertising moved
// to the Swift side (NetService) to avoid the iOS multicast entitlement.
#ifndef ALTLOAD_H
#define ALTLOAD_H

#include <stddef.h>
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef void (*AltLoadReadyCb)(void *ctx,
                                const char *service_id,
                                uint16_t port,
                                const char *const *txt_keys,
                                const char *const *txt_vals,
                                size_t txt_count);

typedef void (*AltLoadPinCb)(const char *pin, void *ctx);

typedef struct {
    char *error;
    char *device_name;
    char *device_model;
    char *device_udid;
    char *pairing_file_path;
    char *host_alt_irk_hex;
} AltLoadResult;

int32_t altload_run_host(const char *bind_addr,
                          uint16_t port,
                          const char *name,
                          const char *model,
                          const char *out_path,
                          AltLoadReadyCb ready_cb,
                          AltLoadPinCb pin_cb,
                          void *ctx,
                          AltLoadResult *out);

void altload_result_free(AltLoadResult *r);

/* Makes the next altload_run_host announce itself to this device's own Bonjour
   responder over loopback, which works without Wi-Fi. Don't also publish it. */
void altload_set_loopback_announce(bool enabled);
/* The identifier the next altload_run_host pairs as; NULL for a new one. */
void altload_set_pairing_identity(const char *identifier);
/* What happened during the last altload_run_host, a line each, for the log.
   Free with altload_string_free. */
char *altload_pairing_notes(void);
/* Ends a running altload_run_host, which fails with "Cancelled.". */
void altload_cancel_host(void);

/* What's in an IPA, as JSON or {"error":...}. Free with altload_string_free. */
char *altload_ipa_describe(const char *ipa);
/* Saves one of an IPA's files (its path inside the .app). NULL when it worked, else why not. */
char *altload_ipa_extract(const char *ipa, const char *path, const char *to);
/* SHA-256 of a file in hex, or NULL. Free with altload_string_free. */
char *altload_sha256(const char *path);
/* Packs a folder into a .zip. NULL when it worked, else why not. */
char *altload_zip(const char *folder, const char *zip);

/* Unpacks a .zip into a folder that exists. 0 when it worked. */
int32_t altload_unzip(const char *zip, const char *folder);

/* Marks a port the app listens on (listening true) or no longer does, so the
   search for this iPhone's pairing service skips it. */
void altload_set_own_port(uint16_t port, bool listening);


/* ---- On-device sideloading (core/src/install/mod.rs) ---- */

typedef void (*AltLoadProgressCb)(void *ctx, const char *stage, double fraction); /* fraction < 0: indeterminate */
typedef void (*AltLoadPromptCb)(void *ctx, int32_t kind, const char *json);       /* 1 = two-factor, 2 = revoke certificates */

typedef struct {
    const char *host;
    uint16_t port;
    const char *identifier; /* TXT "identifier" of _remotepairing._tcp */
    const char *auth_tag;   /* TXT "authTag" */
} AltLoadEndpoint;

typedef struct {
    const char *apple_id;
    const char *password;
    const char *anisette_url;
    const char *pairing_file_path;
    const char *host_name;
    const AltLoadEndpoint *endpoints;
    size_t endpoint_count;
    const char *ipa_path;
    const char *device_name;
    const char *machine_name;
    const char *server_id;
    /* Comma-separated App Store Connect capability IDs to enable on the app's
       App ID before signing (e.g. "INCREASED_MEMORY_LIMIT,PUSH_NOTIFICATIONS").
       NULL or "" for none. */
    const char *capabilities;
    /* App extensions: 0 keep, 1 keep and sign with the main profile, 2 remove. */
    int32_t extensions_mode;
} AltLoadInstallConfig;

typedef struct {
    char *error;
    char *bundle_id;
    char *app_name;
    char *app_version;
    char *udid;
    char *team_id;
    int64_t expiration_unix;
    char *certificates; /* the profile's developer certificates: DER in hex, comma-separated */
} AltLoadInstallResult;

typedef struct AltLoadInstallSession AltLoadInstallSession;

AltLoadInstallSession *altload_install_session_new(void);
int32_t altload_install_session_run(AltLoadInstallSession *session,
                                    const AltLoadInstallConfig *config,
                                    AltLoadProgressCb progress_cb,
                                    AltLoadPromptCb prompt_cb,
                                    void *ctx,
                                    AltLoadInstallResult *out);
int32_t altload_install_session_respond(AltLoadInstallSession *session, const char *response);
void altload_install_session_cancel(AltLoadInstallSession *session);
void altload_install_session_free(AltLoadInstallSession *session);
void altload_install_result_free(AltLoadInstallResult *r);
/* Saves the next install's signed app as an IPA here too. NULL or "" for no. */
void altload_install_session_keep_ipa(AltLoadInstallSession *session, const char *path);
/* Developer team for the next run on this session (installs and account
   requests). NULL or "" uses the first team; so does an ID the account doesn't have. */
void altload_install_session_set_team(AltLoadInstallSession *session, const char *team_id);
/* Asks which team to use (prompt kind 3, {"teams":[…]}) when none was set and the
   account has several. Answer with a team ID, "" for the first, or "abort". */
void altload_install_session_ask_team(AltLoadInstallSession *session, bool ask);
/* Keeps the next install's signing files in this folder; NULL for AltLoad's own. */
void altload_install_session_set_private_folder(AltLoadInstallSession *session, const char *path);
/* Signs AltLoad, AltStore, SideStore or Catalyst in with the install's own Apple ID.
   The details' "signIn" is "given", why it couldn't be, or null for other apps. */
void altload_install_session_give_sign_in(AltLoadInstallSession *session, bool give);
/* Customizes the custom IPA the next install signs. folder holds options.plist, icon/ and
   tweaks/; ellekit is the path of ElleKit's .deb. NULL leaves the app as it is.
   Progress stages that start with "Warning: " are for the user. */
void altload_install_session_customize(AltLoadInstallSession *session, const char *folder, const char *ellekit);
/* What's in an IPA: {"icons":[{title,file}],"files":[…],"libraries":[…],"encrypted":false}
   or {"error":…}. Saves Info.plist and the icons in out_folder. Blocking.
   Free with altload_string_free. */
char *altload_ipa_inspect(const char *ipa, const char *out_folder);
/* Saves the customized app as an unsigned IPA: {"notes":[…]} or {"error":…}. Blocking.
   Free with altload_string_free. */
char *altload_ipa_customize(const char *ipa, const char *folder, const char *ellekit, const char *out);
/* Does what needs the internet first and asks (prompt kind 4, {"need":"tunnel"} or
   {"need":"internet"}) before the other VPN is needed. Answer "go" or "abort".
   udid: this device's, "" if not known; NULL turns it off. */
void altload_install_session_pause_for_vpn(AltLoadInstallSession *session, const char *udid);
/* After a successful install: {"team":{"id","name","type","kind"},"teamNote":…,
   "entitlements":{…the profile's entitlements…}}, or NULL. kind is "free",
   "individual", "organization" or "unknown". Free with altload_string_free. */
char *altload_install_session_details(AltLoadInstallSession *session);


/* Keeps the RSA private key (PKCS#8 DER) of a certificate another app made on this
   Apple ID. The next install signs with it if Apple lists that certificate. 0 on success. */
int32_t altload_offer_signing_key(const char *apple_id, const uint8_t *key, size_t len);

/* ---- Sign a custom IPA with a picked certificate (core/src/install/cert_sign.rs) ----
   A .p12 (certificate + key) and its .mobileprovision, with no Apple ID: the app is
   signed with the certificate and installed over the tunnel. Reuses an
   AltLoadInstallSession for cancel; no prompts. */
typedef struct {
    const char *p12_path;      /* the certificate + private key, a .p12 file */
    const char *p12_password;  /* NULL for the default ("1") */
    const char *profile_path;  /* the .mobileprovision that goes with it */
    const char *pairing_file_path;
    const char *host_name;
    const AltLoadEndpoint *endpoints;
    size_t endpoint_count;
    const char *ipa_path;
    const char *device_name;
    /* App extensions: 0 keep, 1 keep and sign with the main profile, 2 remove. */
    int32_t extensions_mode;
} AltLoadCertInstallConfig;

int32_t altload_cert_install_session_run(AltLoadInstallSession *session,
                                         const AltLoadCertInstallConfig *config,
                                         AltLoadProgressCb progress_cb,
                                         void *ctx,
                                         AltLoadInstallResult *out);

/* ---- Certificate manager: your own Apple ID (core/src/install/mod.rs) ---- */

/* Runs {"op":"overview"}, {"op":"revoke","serials":[...]} or
   {"op":"export","path":"/…/x.p12","exportPassword":"…"} against one of the
   Apple ID's teams ("teamId" in the request, else the first). The overview has
   "team", "teams" (every team on the account) and, after a fallback, "teamNote". Reuses an AltLoadInstallSession for 2FA prompts and cancel.
   Returns 0 with overview JSON in *out_json, or 1 with an error message.
   Free *out_json with altload_string_free. Blocking. */
int32_t altload_account_session_run(AltLoadInstallSession *session,
                                    const char *apple_id,
                                    const char *password,
                                    const char *anisette_url,
                                    const char *request_json,
                                    AltLoadProgressCb progress_cb,
                                    AltLoadPromptCb prompt_cb,
                                    void *ctx,
                                    char **out_json);
void altload_string_free(char *s);

/* Signs an Apple ID out: deletes the session AltLoad keeps after a sign-in. */
void altload_forget_session(const char *apple_id);
/* What sign-ins tell Apple about the device, as JSON with SideStore's names. NULL or "{}"
   for AltLoad's own. Returns 0, or 2 when it can't be read. */
int32_t altload_set_client_config(const char *json);

/* Loopback tunnel (core/src/loopback.rs): AltLoad answers the "AltLoad" tunnel in the
   WireGuard app on 127.0.0.1, reflecting 10.7.0.1 back to this iPhone. */
int32_t altload_loopback_start(void);            /* 0 running, 1 port unavailable */
void altload_loopback_stop(void);
bool altload_loopback_is_running(void);
uint64_t altload_loopback_last_packet(void);     /* unix seconds, 0 = never */
char *altload_loopback_config(void);             /* WireGuard .conf; free with altload_string_free */
char *altload_loopback_error(void);              /* "" when none; free with altload_string_free */

/* Renews apps in place with new provisioning profiles; nothing is reinstalled.
   request_json: {"bundleIds":["com.x.TEAMID",...]}. Same session, prompts and
   config as an install (the IPA fields are ignored). Returns 0 with
   {"results":[{"bundleId","status":"renewed"|"reinstall"|"failed","reason",
   "expires","certificates"}]}, or 1 with an error. Blocking. */
int32_t altload_renew_profiles_run(AltLoadInstallSession *session,
                                   const AltLoadInstallConfig *config,
                                   const char *request_json,
                                   AltLoadProgressCb progress_cb,
                                   AltLoadPromptCb prompt_cb,
                                   void *ctx,
                                   char **out_json);


/* ---- Device ops: on-device AltServer + files into apps (core/src/install/device.rs) ---- */

/* Opens the tunnel from config (pairing_file_path, host_name, endpoints; the
   Apple ID fields are ignored) and runs one op from request_json:
   install_app, install_profiles, remove_profiles, remove_app, take_off_app,
   restore_app_data, list_apps, place_file.
   Returns 0 with result JSON in *out_json, or 1 with an error message.
   Free *out_json with altload_string_free. Blocking. */
int32_t altload_device_run(const AltLoadInstallConfig *config,
                           const char *request_json,
                           AltLoadProgressCb progress_cb,
                           void *ctx,
                           char **out_json);

/* A tunnel later calls reuse while it answers: on mobile data iOS only takes new
   ones in Airplane Mode. 0, or 1 with an error (free with altload_string_free). */
int32_t altload_keep_tunnel(const AltLoadInstallConfig *config, char **out_error);
bool altload_tunnel_is_kept(const char *pairing_file_path);
void altload_drop_tunnel(void);

/* ---- JIT sessions (core/src/install/jit.rs) ---- */

/* A launched (or running) app held by debugserver, driven one packet at a time.
   Every call but altload_debug_stop blocks; use one thread per session. */
typedef struct AltLoadDebugSession AltLoadDebugSession;

/* request_json: {"ddiDir":"/…/DDI","bundleId":"com.x"} to launch the app
   suspended, or {"ddiDir":…,"pid":n} for a running process. Returns 0 with the
   session and {"pid":n} in *out_json, or 1 with an error in *out_json. */
int32_t altload_debug_open(const AltLoadInstallConfig *config,
                           const char *request_json,
                           AltLoadProgressCb progress_cb,
                           void *ctx,
                           AltLoadDebugSession **out_session,
                           char **out_json);
uint64_t altload_debug_pid(const AltLoadDebugSession *session);
/* One GDB remote packet ("vAttach;1a2b", "c", "m1000,4", "D", …); 0 with the reply, 1 with an error. */
int32_t altload_debug_send(const AltLoadDebugSession *session, const char *command, char **out_reply);
/* Resumes with `resume` (NULL or "" for "c") for at most timeout_ms; 0 with the
   stop reply, or an empty reply when it timed out (the app is then paused). */
int32_t altload_debug_continue(const AltLoadDebugSession *session, const char *resume, uint64_t timeout_ms, char **out_reply);
/* Makes [address, address + length) usable for JIT; 0 with "OK", 1 with an error. */
int32_t altload_debug_prepare(const AltLoadDebugSession *session, uint64_t address, uint64_t length, char **out_reply);
/* Ends the call in progress and every later one. Safe from any thread. */
void altload_debug_stop(const AltLoadDebugSession *session);
/* Detaches if still attached, closes the tunnel and frees the session. */
void altload_debug_close(AltLoadDebugSession *session);

/* Move / end a running {"op":"simulate_location"} (which blocks until stopped). */
void altload_location_update(double latitude, double longitude);
void altload_location_stop(void);

/* Ends a running {"op":"watch_logs"} (which blocks until stopped). */
void altload_logs_stop(void);

#ifdef __cplusplus
}
#endif

#endif // ALTLOAD_H
