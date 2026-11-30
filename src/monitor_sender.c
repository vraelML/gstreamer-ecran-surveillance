#include <errno.h>
#include <glib-unix.h>
#include <gst/gst.h>
#include <limits.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    const char *pattern;
    int width;
    int height;
    int fps;
    int port;
    const char *output_path;
    int duration_sec;
    gboolean headless;
    const char *codec;
    const char *overlay_pos;
    const char *team_name;
} SenderConfig;

typedef struct {
    GstElement *pipeline;
    GstElement *balance_elem;
    GMainLoop *loop;
    int duration_sec;
    guint stop_timer_id;
    guint prop_timer_id;
    guint eos_timeout_id;
    gboolean playing;
    gboolean stopping;
    gboolean bright_mode;
    int exit_code;
} AppState;

static void print_usage(const char *prog_name)
{
    printf("Usage: %s [options]\n\n", prog_name);
    printf("Options obligatoires :\n");
    printf("  --pattern <nom>           Mire video : smpte, ball, snow, zone-plate\n");
    printf("  --width <px>              Largeur de l'image (pair, 16..4096)\n");
    printf("  --height <px>             Hauteur de l'image (pair, 16..4096)\n");
    printf("  --fps <n>                 Cadence en images par seconde (1..120)\n");
    printf("  --port <n>                Port UDP local pour l'envoi RTP (1..65535)\n");
    printf("  --output <fichier>        Chemin de sortie (.mkv ou .ts)\n\n");
    printf("Options facultatives :\n");
    printf("  --duration <sec>          Arret propre apres N secondes (1..3600)\n");
    printf("  --headless                Mode sans fenetre (fakesink pour l'apercu)\n");
    printf("  --codec <h264|jpeg>       Codec reseau RTP (defaut : h264)\n");
    printf("  --overlay-position <pos>  top-left, top-center ou bottom-right\n");
    printf("  --team <texte>            Nom(s) affiches sur la video\n");
    printf("  -h, --help                Affiche cette aide\n");
}

static gboolean parse_strict_int(const char *text, int *result)
{
    char *end = NULL;
    long value;

    if (!text || text[0] == '\0') {
        return FALSE;
    }

    errno = 0;
    value = strtol(text, &end, 10);
    if (errno != 0 || end == text || *end != '\0') {
        return FALSE;
    }
    if (value < INT_MIN || value > INT_MAX) {
        return FALSE;
    }

    *result = (int)value;
    return TRUE;
}

static gboolean ends_with(const char *str, const char *suffix)
{
    size_t len_s;
    size_t len_suf;

    if (!str || !suffix) {
        return FALSE;
    }
    len_s = strlen(str);
    len_suf = strlen(suffix);
    if (len_suf > len_s) {
        return FALSE;
    }
    return strcmp(str + (len_s - len_suf), suffix) == 0;
}

static gboolean is_supported_pattern(const char *pattern)
{
    return strcmp(pattern, "smpte") == 0 ||
           strcmp(pattern, "ball") == 0 ||
           strcmp(pattern, "snow") == 0 ||
           strcmp(pattern, "zone-plate") == 0;
}

static gboolean is_supported_position(const char *pos)
{
    return strcmp(pos, "top-left") == 0 ||
           strcmp(pos, "top-center") == 0 ||
           strcmp(pos, "bottom-right") == 0;
}

static gboolean parse_cli_args(int argc, char **argv, SenderConfig *cfg)
{
    gboolean has_width = FALSE;
    gboolean has_height = FALSE;
    gboolean has_fps = FALSE;
    gboolean has_port = FALSE;
    gboolean has_duration = FALSE;

    memset(cfg, 0, sizeof(*cfg));
    cfg->codec = "h264";
    cfg->overlay_pos = "top-left";
    cfg->team_name = "Lilian Macrez";

    for (int i = 1; i < argc; i++) {
        const char *arg = argv[i];

        if (strcmp(arg, "--headless") == 0) {
            cfg->headless = TRUE;
            continue;
        }

        if (strcmp(arg, "--pattern") == 0) {
            if (++i >= argc) {
                fprintf(stderr, "Erreur : valeur manquante apres --pattern\n");
                return FALSE;
            }
            cfg->pattern = argv[i];
        } else if (strcmp(arg, "--width") == 0) {
            if (++i >= argc || !parse_strict_int(argv[i], &cfg->width)) {
                fprintf(stderr, "Erreur : --width attend un entier valide\n");
                return FALSE;
            }
            has_width = TRUE;
        } else if (strcmp(arg, "--height") == 0) {
            if (++i >= argc || !parse_strict_int(argv[i], &cfg->height)) {
                fprintf(stderr, "Erreur : --height attend un entier valide\n");
                return FALSE;
            }
            has_height = TRUE;
        } else if (strcmp(arg, "--fps") == 0) {
            if (++i >= argc || !parse_strict_int(argv[i], &cfg->fps)) {
                fprintf(stderr, "Erreur : --fps attend un entier valide\n");
                return FALSE;
            }
            has_fps = TRUE;
        } else if (strcmp(arg, "--port") == 0) {
            if (++i >= argc || !parse_strict_int(argv[i], &cfg->port)) {
                fprintf(stderr, "Erreur : --port attend un entier valide\n");
                return FALSE;
            }
            has_port = TRUE;
        } else if (strcmp(arg, "--output") == 0) {
            if (++i >= argc) {
                fprintf(stderr, "Erreur : valeur manquante apres --output\n");
                return FALSE;
            }
            cfg->output_path = argv[i];
        } else if (strcmp(arg, "--duration") == 0) {
            if (++i >= argc || !parse_strict_int(argv[i], &cfg->duration_sec)) {
                fprintf(stderr, "Erreur : --duration attend un entier valide\n");
                return FALSE;
            }
            has_duration = TRUE;
        } else if (strcmp(arg, "--codec") == 0) {
            if (++i >= argc) {
                fprintf(stderr, "Erreur : valeur manquante apres --codec\n");
                return FALSE;
            }
            cfg->codec = argv[i];
        } else if (strcmp(arg, "--overlay-position") == 0) {
            if (++i >= argc) {
                fprintf(stderr, "Erreur : valeur manquante apres --overlay-position\n");
                return FALSE;
            }
            cfg->overlay_pos = argv[i];
        } else if (strcmp(arg, "--team") == 0) {
            if (++i >= argc) {
                fprintf(stderr, "Erreur : valeur manquante apres --team\n");
                return FALSE;
            }
            cfg->team_name = argv[i];
        } else {
            fprintf(stderr, "Erreur : option inconnue '%s' (voir --help)\n", arg);
            return FALSE;
        }
    }

    if (!cfg->pattern || !has_width || !has_height || !has_fps || !has_port || !cfg->output_path) {
        fprintf(stderr,
                "Erreur : arguments obligatoires manquants "
                "(--pattern, --width, --height, --fps, --port, --output).\n");
        return FALSE;
    }

    if (!is_supported_pattern(cfg->pattern)) {
        fprintf(stderr, "Erreur : mire non supportee '%s' (attendu : smpte, ball, snow, zone-plate)\n",
                cfg->pattern);
        return FALSE;
    }

    if (cfg->width < 16 || cfg->width > 4096 || (cfg->width % 2) != 0) {
        fprintf(stderr, "Erreur : largeur invalide (%d), valeur paire entre 16 et 4096 attendue\n",
                cfg->width);
        return FALSE;
    }
    if (cfg->height < 16 || cfg->height > 4096 || (cfg->height % 2) != 0) {
        fprintf(stderr, "Erreur : hauteur invalide (%d), valeur paire entre 16 et 4096 attendue\n",
                cfg->height);
        return FALSE;
    }
    if (cfg->fps < 1 || cfg->fps > 120) {
        fprintf(stderr, "Erreur : cadence invalide (%d), attendue entre 1 et 120 fps\n", cfg->fps);
        return FALSE;
    }
    if (cfg->port < 1 || cfg->port > 65535) {
        fprintf(stderr, "Erreur : port UDP invalide (%d), attendu entre 1 et 65535\n", cfg->port);
        return FALSE;
    }
    if (!ends_with(cfg->output_path, ".mkv") && !ends_with(cfg->output_path, ".ts")) {
        fprintf(stderr, "Erreur : le fichier de sortie doit finir par .mkv ou .ts (%s)\n",
                cfg->output_path);
        return FALSE;
    }
    if (has_duration && (cfg->duration_sec < 1 || cfg->duration_sec > 3600)) {
        fprintf(stderr, "Erreur : duree invalide (%d), attendue entre 1 et 3600 secondes\n",
                cfg->duration_sec);
        return FALSE;
    }
    if (strcmp(cfg->codec, "h264") != 0 && strcmp(cfg->codec, "jpeg") != 0) {
        fprintf(stderr, "Erreur : codec reseau invalide '%s' (h264 ou jpeg attendu)\n", cfg->codec);
        return FALSE;
    }
    if (!is_supported_position(cfg->overlay_pos)) {
        fprintf(stderr, "Erreur : position d'overlay invalide '%s'\n", cfg->overlay_pos);
        return FALSE;
    }

    return TRUE;
}

static GstElement *build_sender_pipeline(const SenderConfig *cfg)
{
    const char *preview_sink = cfg->headless ? "fakesink sync=false" : "ximagesink sync=false";
    const char *muxer = ends_with(cfg->output_path, ".mkv") ? "matroskamux" : "mpegtsmux";
    const char *valign = "top";
    const char *halign = "left";
    const char *net_chain;
    GString *desc;
    GError *err = NULL;
    GstElement *pipeline;
    GstElement *info_overlay;
    GstElement *file_sink;
    gchar *overlay_text;

    if (strcmp(cfg->overlay_pos, "top-center") == 0) {
        halign = "center";
    } else if (strcmp(cfg->overlay_pos, "bottom-right") == 0) {
        valign = "bottom";
        halign = "right";
    }

    /* En H.264 reseau, on force des images cles frequentes et l'envoi SPS/PPS
       pour qu'un recepteur demarre apres coup puisse decoder rapidement. */
    if (strcmp(cfg->codec, "jpeg") == 0) {
        net_chain = "jpegenc ! rtpjpegpay pt=96";
    } else {
        net_chain = "x264enc tune=zerolatency speed-preset=ultrafast bitrate=600 key-int-max=15 ! "
                    "h264parse ! rtph264pay pt=96 config-interval=-1";
    }

    desc = g_string_new(NULL);
    /* Source commune + incrustations avant le tee */
    g_string_append_printf(
        desc,
        "videotestsrc is-live=true pattern=%s ! "
        "video/x-raw,format=I420,width=%d,height=%d,framerate=%d/1 ! "
        "videobalance name=video_balance ! "
        "textoverlay name=info_overlay valignment=%s halignment=%s shaded-background=true font-desc=\"Sans 14\" ! "
        "timeoverlay name=clock_overlay valignment=bottom halignment=left shaded-background=true font-desc=\"Sans 12\" ! "
        "tee name=splitter ",
        cfg->pattern, cfg->width, cfg->height, cfg->fps, valign, halign);

    /* Branche A : apercu local (ou fakesink en mode headless) */
    g_string_append_printf(
        desc,
        "splitter. ! queue name=q_preview leaky=downstream max-size-buffers=4 ! "
        "videoconvert ! %s ",
        preview_sink);

    /* Branche B : enregistrement fichier */
    g_string_append_printf(
        desc,
        "splitter. ! queue name=q_record ! "
        "x264enc tune=zerolatency speed-preset=ultrafast bitrate=800 key-int-max=%d ! "
        "h264parse ! %s ! filesink name=file_sink sync=false ",
        cfg->fps, muxer);

    /* Branche C : envoi RTP sur UDP en boucle locale */
    g_string_append_printf(
        desc,
        "splitter. ! queue name=q_network leaky=downstream max-size-buffers=10 ! "
        "%s ! udpsink host=127.0.0.1 port=%d sync=false async=false",
        net_chain, cfg->port);

    pipeline = gst_parse_launch(desc->str, &err);
    g_string_free(desc, TRUE);

    if (err != NULL || pipeline == NULL) {
        fprintf(stderr, "Erreur lors de la construction du pipeline : %s\n",
                err ? err->message : "gst_parse_launch a retourne NULL");
        g_clear_error(&err);
        if (pipeline != NULL) {
            gst_object_unref(pipeline);
        }
        return NULL;
    }

    info_overlay = gst_bin_get_by_name(GST_BIN(pipeline), "info_overlay");
    file_sink = gst_bin_get_by_name(GST_BIN(pipeline), "file_sink");
    if (!info_overlay || !file_sink) {
        fprintf(stderr, "Erreur interne : element info_overlay ou file_sink introuvable\n");
        if (info_overlay) {
            gst_object_unref(info_overlay);
        }
        if (file_sink) {
            gst_object_unref(file_sink);
        }
        gst_object_unref(pipeline);
        return NULL;
    }

    overlay_text = g_strdup_printf("%s | %dx%d @ %d fps",
                                   cfg->team_name, cfg->width, cfg->height, cfg->fps);
    g_object_set(info_overlay, "text", overlay_text, NULL);
    g_object_set(file_sink, "location", cfg->output_path, NULL);

    g_free(overlay_text);
    gst_object_unref(info_overlay);
    gst_object_unref(file_sink);
    return pipeline;
}

static gboolean on_dynamic_property_tick(gpointer user_data)
{
    AppState *app = (AppState *)user_data;

    if (app->stopping || !app->balance_elem) {
        app->prop_timer_id = 0;
        return G_SOURCE_REMOVE;
    }

    app->bright_mode = !app->bright_mode;
    gdouble brightness = app->bright_mode ? 0.20 : 0.00;
    g_object_set(app->balance_elem, "brightness", brightness, NULL);

    printf("DYNAMIC_PROPERTY element=video_balance property=brightness value=%s\n",
           app->bright_mode ? "0.20" : "0.00");
    fflush(stdout);
    return G_SOURCE_CONTINUE;
}

static gboolean on_eos_timeout(gpointer user_data)
{
    AppState *app = (AppState *)user_data;

    app->eos_timeout_id = 0;
    app->exit_code = EXIT_FAILURE;
    fprintf(stderr, "Erreur : delai depasse en attendant EOS apres la demande d'arret\n");
    g_main_loop_quit(app->loop);
    return G_SOURCE_REMOVE;
}

static void request_clean_stop(AppState *app)
{
    if (app->stopping) {
        return;
    }
    app->stopping = TRUE;

    /* On envoie EOS dans le pipeline pour laisser le muxer ecrire l'index final */
    if (!gst_element_send_event(app->pipeline, gst_event_new_eos())) {
        fprintf(stderr, "Erreur : echec lors de l'envoi de l'evenement EOS\n");
        app->exit_code = EXIT_FAILURE;
        g_main_loop_quit(app->loop);
        return;
    }

    app->eos_timeout_id = g_timeout_add_seconds(5, on_eos_timeout, app);
}

static gboolean on_duration_expired(gpointer user_data)
{
    AppState *app = (AppState *)user_data;

    app->stop_timer_id = 0;
    request_clean_stop(app);
    return G_SOURCE_REMOVE;
}

static gboolean on_unix_signal(gpointer user_data)
{
    AppState *app = (AppState *)user_data;

    request_clean_stop(app);
    return G_SOURCE_CONTINUE;
}

static gboolean on_bus_message(GstBus *bus, GstMessage *msg, gpointer user_data)
{
    AppState *app = (AppState *)user_data;
    (void)bus;

    switch (GST_MESSAGE_TYPE(msg)) {
    case GST_MESSAGE_ERROR: {
        GError *err = NULL;
        gchar *debug_info = NULL;

        gst_message_parse_error(msg, &err, &debug_info);
        fprintf(stderr, "Erreur GStreamer depuis '%s' : %s\n",
                GST_OBJECT_NAME(msg->src), err ? err->message : "inconnue");
        if (debug_info != NULL) {
            fprintf(stderr, "Debug GStreamer : %s\n", debug_info);
        }

        g_clear_error(&err);
        g_free(debug_info);
        app->exit_code = EXIT_FAILURE;
        g_main_loop_quit(app->loop);
        break;
    }
    case GST_MESSAGE_WARNING: {
        GError *warn = NULL;
        gchar *debug_info = NULL;

        gst_message_parse_warning(msg, &warn, &debug_info);
        fprintf(stderr, "Avertissement GStreamer depuis '%s' : %s\n",
                GST_OBJECT_NAME(msg->src), warn ? warn->message : "inconnu");
        g_clear_error(&warn);
        g_free(debug_info);
        break;
    }
    case GST_MESSAGE_EOS:
        printf("EOS_RECEIVED\n");
        fflush(stdout);
        g_main_loop_quit(app->loop);
        break;
    case GST_MESSAGE_STATE_CHANGED:
        if (GST_MESSAGE_SRC(msg) == GST_OBJECT(app->pipeline) && !app->playing) {
            GstState new_state = GST_STATE_NULL;
            gst_message_parse_state_changed(msg, NULL, &new_state, NULL);
            if (new_state == GST_STATE_PLAYING) {
                app->playing = TRUE;
                printf("PIPELINE_STATE=PLAYING\n");
                fflush(stdout);

                /* Exporte le graphe DOT si GST_DEBUG_DUMP_DOT_DIR est defini */
                GST_DEBUG_BIN_TO_DOT_FILE(GST_BIN(app->pipeline),
                                          GST_DEBUG_GRAPH_SHOW_MEDIA_TYPE,
                                          "monitor_sender");

                app->prop_timer_id = g_timeout_add_seconds(5, on_dynamic_property_tick, app);
                if (app->duration_sec > 0) {
                    app->stop_timer_id = g_timeout_add_seconds(
                        (guint)app->duration_sec, on_duration_expired, app);
                }
            }
        }
        break;
    default:
        break;
    }

    return G_SOURCE_CONTINUE;
}

int main(int argc, char **argv)
{
    SenderConfig cfg;
    AppState app;
    GstBus *bus = NULL;
    guint bus_watch_id = 0;
    guint sigint_id = 0;
    guint sigterm_id = 0;
    GstStateChangeReturn state_ret;

    /* Gestion rapide de --help avant gst_init */
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--help") == 0 || strcmp(argv[i], "-h") == 0) {
            print_usage(argv[0]);
            return EXIT_SUCCESS;
        }
    }

    gst_init(&argc, &argv);

    if (!parse_cli_args(argc, argv, &cfg)) {
        return EXIT_FAILURE;
    }

    memset(&app, 0, sizeof(app));
    app.duration_sec = cfg.duration_sec;
    app.exit_code = EXIT_SUCCESS;

    app.pipeline = build_sender_pipeline(&cfg);
    if (!app.pipeline) {
        return EXIT_FAILURE;
    }

    app.balance_elem = gst_bin_get_by_name(GST_BIN(app.pipeline), "video_balance");
    if (!app.balance_elem) {
        fprintf(stderr, "Erreur interne : element video_balance introuvable\n");
        gst_object_unref(app.pipeline);
        return EXIT_FAILURE;
    }

    app.loop = g_main_loop_new(NULL, FALSE);
    bus = gst_element_get_bus(app.pipeline);
    bus_watch_id = gst_bus_add_watch(bus, on_bus_message, &app);
    sigint_id = g_unix_signal_add(SIGINT, on_unix_signal, &app);
    sigterm_id = g_unix_signal_add(SIGTERM, on_unix_signal, &app);

    state_ret = gst_element_set_state(app.pipeline, GST_STATE_PLAYING);
    if (state_ret == GST_STATE_CHANGE_FAILURE) {
        GstMessage *err_msg = gst_bus_timed_pop_filtered(bus, 0, GST_MESSAGE_ERROR);
        app.exit_code = EXIT_FAILURE;
        if (err_msg != NULL) {
            on_bus_message(bus, err_msg, &app);
            gst_message_unref(err_msg);
        } else {
            fprintf(stderr, "Erreur : impossible de passer le pipeline a l'etat PLAYING\n");
        }
    } else {
        g_main_loop_run(app.loop);
    }

    /* Liberation propre de toutes les sources GLib et objets GStreamer */
    if (app.stop_timer_id != 0) {
        g_source_remove(app.stop_timer_id);
    }
    if (app.prop_timer_id != 0) {
        g_source_remove(app.prop_timer_id);
    }
    if (app.eos_timeout_id != 0) {
        g_source_remove(app.eos_timeout_id);
    }
    g_source_remove(sigint_id);
    g_source_remove(sigterm_id);
    g_source_remove(bus_watch_id);

    gst_element_set_state(app.pipeline, GST_STATE_NULL);
    gst_object_unref(bus);
    gst_object_unref(app.balance_elem);
    gst_object_unref(app.pipeline);
    g_main_loop_unref(app.loop);

    return app.exit_code;
}
