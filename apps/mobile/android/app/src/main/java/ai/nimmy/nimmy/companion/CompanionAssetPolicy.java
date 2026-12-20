package ai.nimmy.nimmy.companion;

import java.net.URI;
import java.net.URISyntaxException;

/** The complete resource authority for the offline companion WebView. */
public final class CompanionAssetPolicy {
    public static final String START_URL = "https://nimmy-companion.local/index.html";

    public static final String JELLY_URL = "https://nimmy-companion.local/jelly/index.html";

    private CompanionAssetPolicy() {}

    /** Returns an immutable fixed asset mapping, or null. Never normalizes paths. */
    public static Asset resolve(String url, String method) {
        if (url == null || url.length() > 2048 || !"GET".equals(method)) return null;
        final URI uri;
        try {
            uri = new URI(url);
        } catch (URISyntaxException invalid) {
            return null;
        }
        if (!"https".equals(uri.getScheme()) || uri.isOpaque()
                || !"nimmy-companion.local".equals(uri.getRawAuthority())
                || uri.getRawQuery() != null || uri.getRawFragment() != null) {
            return null;
        }
        String path = uri.getRawPath();
        if (path == null) return null;
        return switch (path) {
            case "/jelly/index.html" -> new Asset("jelly/index.html", "text/html");
            case "/jelly/jelly.js" -> new Asset("jelly/jelly.js", "application/javascript");
            case "/jelly/three.core.js" -> new Asset("jelly/three.core.js", "application/javascript");
            case "/jelly/three.module.js" -> new Asset("jelly/three.module.js", "application/javascript");
            case "/index.html" -> new Asset("companion/index.html", "text/html");
            case "/viewer.js" -> new Asset("companion/viewer.js", "application/javascript");
            case "/nimmy-purple-ai.glb" -> new Asset("companion/nimmy-purple-ai.glb", "model/gltf-binary");
            case "/nimmy-purple-ai-poster.webp" -> new Asset("companion/nimmy-purple-ai-poster.webp", "image/webp");
            default -> null;
        };
    }

    public static final class Asset {
        private final String assetPath;
        private final String mimeType;

        private Asset(String assetPath, String mimeType) {
            this.assetPath = assetPath;
            this.mimeType = mimeType;
        }

        public String getAssetPath() { return assetPath; }
        public String getMimeType() { return mimeType; }
    }
}
