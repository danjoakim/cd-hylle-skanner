<?php
/**
 * Plugin Name: Olavesen anmeldelser
 * Description: Plateanmeldelser med terningkast. Egen innholdstype «Anmeldelse» med faste felt (artist, album, år, format, terningkast, Discogs), faktaboks og terning øverst i innlegget, strukturerte data via Yoast, og mottak av utkast fra appen Skivejeger via WordPress sitt REST-API.
 * Version: 1.0.0
 * Author: Dan Joakim Olavesen
 * Text Domain: olavesen-anmeldelser
 * Requires at least: 6.0
 * Requires PHP: 7.4
 */

if (!defined('ABSPATH')) {
    exit;
}

const OLAVESEN_ANM_VERSJON = '1.0.0';

/** Feltene på en anmeldelse. Nøkkel => [type, etikett]. */
function olavesen_anm_felt(): array
{
    return [
        'olavesen_artist'      => ['string', 'Artist'],
        'olavesen_album'       => ['string', 'Album'],
        'olavesen_aar'         => ['string', 'Utgitt (år)'],
        'olavesen_format'      => ['string', 'Format (CD, LP, kassett)'],
        'olavesen_plateselskap'=> ['string', 'Plateselskap'],
        'olavesen_terningkast' => ['integer', 'Terningkast (1–6)'],
        'olavesen_discogs'     => ['string', 'Discogs-lenke'],
    ];
}

/* ------------------------------------------------------------------------
 * Innholdstype og felt
 * --------------------------------------------------------------------- */

add_action('init', 'olavesen_anm_registrer');

function olavesen_anm_registrer()
{
    register_post_type('anmeldelse', [
        'labels' => [
            'name'               => 'Anmeldelser',
            'singular_name'      => 'Anmeldelse',
            'add_new'            => 'Ny anmeldelse',
            'add_new_item'       => 'Ny anmeldelse',
            'edit_item'          => 'Rediger anmeldelse',
            'view_item'          => 'Vis anmeldelse',
            'all_items'          => 'Alle anmeldelser',
            'search_items'       => 'Søk i anmeldelser',
            'not_found'          => 'Ingen anmeldelser funnet',
            'menu_name'          => 'Anmeldelser',
        ],
        'public'        => true,
        'has_archive'   => 'anmeldelser',
        'rewrite'       => ['slug' => 'anmeldelser', 'with_front' => false],
        'menu_icon'     => 'dashicons-album',
        'menu_position' => 5,
        'show_in_rest'  => true,
        'rest_base'     => 'anmeldelser',
        'supports'      => ['title', 'editor', 'excerpt', 'thumbnail', 'author', 'custom-fields', 'revisions'],
        'taxonomies'    => ['category', 'post_tag'],
    ]);

    foreach (olavesen_anm_felt() as $nokkel => [$type, $etikett]) {
        register_post_meta('anmeldelse', $nokkel, [
            'type'              => $type,
            'description'       => $etikett,
            'single'            => true,
            'show_in_rest'      => true,
            'sanitize_callback' => $type === 'integer' ? 'olavesen_anm_rens_terning' : 'sanitize_text_field',
            'auth_callback'     => function () {
                return current_user_can('edit_posts');
            },
        ]);
    }
}

function olavesen_anm_rens_terning($verdi)
{
    $tall = (int) $verdi;
    return ($tall >= 1 && $tall <= 6) ? $tall : 0;
}

/* Lenkene /anmeldelser/ må registreres når tillegget slås på. */
register_activation_hook(__FILE__, function () {
    olavesen_anm_registrer();
    flush_rewrite_rules();
});
register_deactivation_hook(__FILE__, 'flush_rewrite_rules');

/* ------------------------------------------------------------------------
 * Feltboks i redigeringen
 * --------------------------------------------------------------------- */

add_action('add_meta_boxes', function () {
    add_meta_box('olavesen_platefakta', 'Plate og terningkast', 'olavesen_anm_feltboks', 'anmeldelse', 'side', 'high');
});

function olavesen_anm_feltboks($post)
{
    wp_nonce_field('olavesen_anm_lagre', 'olavesen_anm_nonce');
    foreach (olavesen_anm_felt() as $nokkel => [$type, $etikett]) {
        $verdi = get_post_meta($post->ID, $nokkel, true);
        echo '<p><label for="' . esc_attr($nokkel) . '"><strong>' . esc_html($etikett) . '</strong></label><br>';
        if ($nokkel === 'olavesen_terningkast') {
            echo '<select id="' . esc_attr($nokkel) . '" name="' . esc_attr($nokkel) . '">';
            echo '<option value="0">–</option>';
            for ($i = 1; $i <= 6; $i++) {
                echo '<option value="' . $i . '"' . selected((int) $verdi, $i, false) . '>' . $i . '</option>';
            }
            echo '</select>';
        } else {
            echo '<input type="text" class="widefat" id="' . esc_attr($nokkel) . '" name="' . esc_attr($nokkel) . '" value="' . esc_attr($verdi) . '">';
        }
        echo '</p>';
    }
}

add_action('save_post_anmeldelse', function ($post_id) {
    if (!isset($_POST['olavesen_anm_nonce']) || !wp_verify_nonce($_POST['olavesen_anm_nonce'], 'olavesen_anm_lagre')) {
        return;
    }
    if ((defined('DOING_AUTOSAVE') && DOING_AUTOSAVE) || !current_user_can('edit_post', $post_id)) {
        return;
    }
    foreach (olavesen_anm_felt() as $nokkel => [$type, $etikett]) {
        if (!isset($_POST[$nokkel])) {
            continue;
        }
        $verdi = wp_unslash($_POST[$nokkel]);
        $verdi = $type === 'integer' ? olavesen_anm_rens_terning($verdi) : sanitize_text_field($verdi);
        update_post_meta($post_id, $nokkel, $verdi);
    }
});

/* Terningkast som egen kolonne i oversikten. */
add_filter('manage_anmeldelse_posts_columns', function ($kolonner) {
    $kolonner['olavesen_terning'] = 'Terning';
    return $kolonner;
});
add_action('manage_anmeldelse_posts_custom_column', function ($kolonne, $post_id) {
    if ($kolonne === 'olavesen_terning') {
        $terning = (int) get_post_meta($post_id, 'olavesen_terningkast', true);
        echo $terning ? esc_html($terning) : '–';
    }
}, 10, 2);

/* ------------------------------------------------------------------------
 * Visning: terning, faktaboks og kortkoder
 * --------------------------------------------------------------------- */

/** Terningen som SVG, så den ser lik ut i alle temaer. */
function olavesen_anm_terning_svg(int $verdi, int $storrelse = 72): string
{
    if ($verdi < 1 || $verdi > 6) {
        return '';
    }
    $prikker = [
        1 => [[50, 50]],
        2 => [[28, 28], [72, 72]],
        3 => [[28, 28], [50, 50], [72, 72]],
        4 => [[28, 28], [72, 28], [28, 72], [72, 72]],
        5 => [[28, 28], [72, 28], [50, 50], [28, 72], [72, 72]],
        6 => [[28, 26], [72, 26], [28, 50], [72, 50], [28, 74], [72, 74]],
    ];
    $sirkler = '';
    foreach ($prikker[$verdi] as [$x, $y]) {
        $sirkler .= '<circle cx="' . $x . '" cy="' . $y . '" r="9" fill="#fff"/>';
    }
    return '<svg class="olavesen-terning" width="' . $storrelse . '" height="' . $storrelse . '" viewBox="0 0 100 100" role="img" aria-label="Terningkast ' . $verdi . '">'
        . '<rect x="2" y="2" width="96" height="96" rx="18" fill="#B4410F"/>' . $sirkler . '</svg>';
}

function olavesen_anm_data(int $post_id): array
{
    $data = [];
    foreach (array_keys(olavesen_anm_felt()) as $nokkel) {
        $data[str_replace('olavesen_', '', $nokkel)] = get_post_meta($post_id, $nokkel, true);
    }
    return $data;
}

function olavesen_anm_hode(int $post_id): string
{
    $d = olavesen_anm_data($post_id);
    $linje = array_filter([$d['aar'] ?? '', $d['format'] ?? '', $d['plateselskap'] ?? '']);
    $html = '<div class="olavesen-anmeldelse-hode">';
    $html .= olavesen_anm_terning_svg((int) ($d['terningkast'] ?? 0));
    $html .= '<div class="olavesen-anmeldelse-plate">';
    if (!empty($d['artist'])) {
        $html .= '<div class="olavesen-artist">' . esc_html($d['artist']) . '</div>';
    }
    if (!empty($d['album'])) {
        $html .= '<div class="olavesen-album">' . esc_html($d['album']) . '</div>';
    }
    if ($linje) {
        $html .= '<div class="olavesen-detaljer">' . esc_html(implode(' · ', $linje)) . '</div>';
    }
    $html .= '</div></div>';
    return $html;
}

function olavesen_anm_fakta(int $post_id): string
{
    $d = olavesen_anm_data($post_id);
    $rader = [
        'Artist'       => $d['artist'] ?? '',
        'Album'        => $d['album'] ?? '',
        'Utgitt'       => $d['aar'] ?? '',
        'Format'       => $d['format'] ?? '',
        'Plateselskap' => $d['plateselskap'] ?? '',
    ];
    $html = '<aside class="olavesen-platefakta"><h2>Om plata</h2><dl>';
    foreach ($rader as $etikett => $verdi) {
        if ($verdi !== '' && $verdi !== null) {
            $html .= '<dt>' . esc_html($etikett) . '</dt><dd>' . esc_html($verdi) . '</dd>';
        }
    }
    $terning = (int) ($d['terningkast'] ?? 0);
    if ($terning) {
        $html .= '<dt>Terningkast</dt><dd>' . $terning . '</dd>';
    }
    $html .= '</dl>';
    if (!empty($d['discogs'])) {
        $html .= '<p><a href="' . esc_url($d['discogs']) . '" rel="nofollow noopener" target="_blank">Se utgaven på Discogs</a></p>';
    }
    return $html . '</aside>';
}

/*
 * Uten Elementor Pro (eller uten egen mal) legges terning og faktaboks rundt teksten automatisk.
 * Med en egen Elementor-mal kan du slå det av med filteret og bruke kortkodene i stedet.
 */
add_filter('the_content', function ($innhold) {
    if (!is_singular('anmeldelse') || !in_the_loop() || !is_main_query()) {
        return $innhold;
    }
    if (!apply_filters('olavesen_anm_auto_visning', true)) {
        return $innhold;
    }
    $id = get_the_ID();
    return olavesen_anm_hode($id) . $innhold . olavesen_anm_fakta($id);
}, 5);

add_shortcode('olavesen_terning', function ($attr) {
    $attr = shortcode_atts(['storrelse' => 72], $attr);
    return olavesen_anm_terning_svg((int) get_post_meta(get_the_ID(), 'olavesen_terningkast', true), (int) $attr['storrelse']);
});
add_shortcode('olavesen_platehode', fn() => olavesen_anm_hode(get_the_ID()));
add_shortcode('olavesen_platefakta', fn() => olavesen_anm_fakta(get_the_ID()));

add_action('wp_enqueue_scripts', function () {
    if (!is_singular('anmeldelse') && !is_post_type_archive('anmeldelse')) {
        return;
    }
    wp_register_style('olavesen-anmeldelser', false, [], OLAVESEN_ANM_VERSJON);
    wp_enqueue_style('olavesen-anmeldelser');
    wp_add_inline_style('olavesen-anmeldelser', '
        .olavesen-anmeldelse-hode{display:flex;align-items:center;gap:20px;margin:0 0 28px}
        .olavesen-anmeldelse-hode .olavesen-terning{flex:none}
        .olavesen-artist{font-size:1.05em;opacity:.75}
        .olavesen-album{font-size:1.6em;font-weight:700;line-height:1.2}
        .olavesen-detaljer{font-size:.9em;opacity:.7;margin-top:2px}
        .olavesen-platefakta{margin:36px 0 0;padding:20px 24px;border-left:4px solid #B4410F;background:rgba(180,65,15,.06)}
        .olavesen-platefakta h2{font-size:1.1em;margin:0 0 10px}
        .olavesen-platefakta dl{display:grid;grid-template-columns:max-content 1fr;gap:4px 16px;margin:0}
        .olavesen-platefakta dt{font-weight:600}
        .olavesen-platefakta dd{margin:0}
    ');
});

/* ------------------------------------------------------------------------
 * Strukturerte data (schema.org Review av MusicAlbum)
 * --------------------------------------------------------------------- */

function olavesen_anm_schema(int $post_id): ?array
{
    $d = olavesen_anm_data($post_id);
    if (empty($d['album'])) {
        return null;
    }
    $album = ['@type' => 'MusicAlbum', 'name' => $d['album']];
    if (!empty($d['artist'])) {
        $album['byArtist'] = ['@type' => 'MusicGroup', 'name' => $d['artist']];
    }
    if (!empty($d['aar'])) {
        $album['datePublished'] = $d['aar'];
    }
    if (!empty($d['discogs'])) {
        $album['sameAs'] = $d['discogs'];
    }
    $anmeldelse = [
        '@type'         => 'Review',
        '@id'           => get_permalink($post_id) . '#anmeldelse',
        'name'          => get_the_title($post_id),
        'itemReviewed'  => $album,
        'author'        => ['@type' => 'Person', 'name' => get_the_author_meta('display_name', get_post_field('post_author', $post_id))],
        'datePublished' => get_the_date('c', $post_id),
        'inLanguage'    => 'nb-NO',
        'url'           => get_permalink($post_id),
    ];
    $terning = (int) ($d['terningkast'] ?? 0);
    if ($terning) {
        $anmeldelse['reviewRating'] = ['@type' => 'Rating', 'ratingValue' => $terning, 'bestRating' => 6, 'worstRating' => 1];
    }
    return $anmeldelse;
}

/* Med Yoast legges anmeldelsen inn i Yoast sin schema-graf; uten Yoast skrives den selv. */
add_filter('wpseo_schema_graph', function ($graf) {
    if (is_singular('anmeldelse') && ($node = olavesen_anm_schema(get_the_ID()))) {
        $graf[] = $node;
    }
    return $graf;
});
add_action('wp_head', function () {
    if (defined('WPSEO_VERSION') || !is_singular('anmeldelse')) {
        return;
    }
    $node = olavesen_anm_schema(get_the_ID());
    if ($node) {
        echo '<script type="application/ld+json">' . wp_json_encode(['@context' => 'https://schema.org'] + $node) . '</script>' . "\n";
    }
});
