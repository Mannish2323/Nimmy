import ai.nimmy.nimmy.companion.CompanionAssetPolicy;

public final class CompanionAssetPolicyHostTest {
    private static int assertions;

    private static void check(boolean condition, String label) {
        assertions++;
        if (!condition) throw new AssertionError(label);
    }

    public static void main(String[] args) {
        String origin = "https://nimmy-companion.local";
        String[][] files = {
            {"jelly/index.html", "text/html"},
            {"jelly/jelly.js", "application/javascript"},
            {"jelly/three.core.js", "application/javascript"},
            {"jelly/three.module.js", "application/javascript"},
            {"index.html", "text/html"},
            {"viewer.js", "application/javascript"},
            {"nimmy-purple-ai.glb", "model/gltf-binary"},
            {"nimmy-purple-ai-poster.webp", "image/webp"}
        };
        for (String[] file : files) {
            String url = origin + "/" + file[0];
            CompanionAssetPolicy.Asset asset = CompanionAssetPolicy.resolve(url, "GET");
            check(asset != null, "Allow " + file[0]);
            check(asset.getAssetPath().equals(file[0].startsWith("jelly/") ? file[0] : "companion/" + file[0]), "Fixed path " + file[0]);
            check(asset.getMimeType().equals(file[1]), "Fixed MIME " + file[0]);
            for (String suffix : new String[] {"?", "?v=1", "#", "#fragment", "/", ".bak", "%00"}) {
                check(CompanionAssetPolicy.resolve(url + suffix, "GET") == null, "Deny suffix " + suffix);
            }
            for (String method : new String[] {"POST", "HEAD", "PUT", "DELETE", "OPTIONS", "get", "", null}) {
                check(CompanionAssetPolicy.resolve(url, method) == null, "Deny method " + method);
            }
        }
        String[] denied = {
            null, "", "/index.html", "//nimmy-companion.local/index.html",
            "http://nimmy-companion.local/index.html", "HTTPS://nimmy-companion.local/index.html",
            "https://example.com/index.html", "https://nimmy-companion.local.example.com/index.html",
            "https://nimmy-companion.local@evil.example/index.html",
            "https://owner@nimmy-companion.local/index.html",
            "https://nimmy-companion.local:443/index.html", "https://nimmy-companion.local:/index.html",
            "https://nimmy-companion.local:8443/index.html", "https://NIMMY-COMPANION.local/index.html",
            origin, origin + "/", origin + "/favicon.ico", origin + "/nimmy-purple-ai-avatar.webp",
            origin + "/../index.html", origin + "/x/../index.html", origin + "/./index.html",
            origin + "/%69ndex.html", origin + "/%2e%2e/index.html", origin + "/%2Findex.html",
            origin + "//index.html", origin + "/index.html%2f..%2fviewer.js",
            origin + "/viewer.js%3Fignored", origin + "/index.html;param",
            "file:///android_asset/companion/index.html", "content://nimmy/index.html",
            "javascript:alert(1)", "data:text/html,hello", "blob:" + origin + "/object",
            " " + origin + "/index.html", origin + "/index.html\n",
            origin + "/\\index.html", origin + "/%", origin + "/%C0%AFindex.html",
            origin + "/" + "x".repeat(2050)
        };
        for (String url : denied) {
            check(CompanionAssetPolicy.resolve(url, "GET") == null, "Deny URL " + url);
        }
        check(CompanionAssetPolicy.resolve(CompanionAssetPolicy.START_URL, "GET") != null, "Start URL admitted");
        System.out.println("PASS companion asset policy: " + files.length + " fixed assets; " + assertions + " assertions.");
        System.out.println("Production Java URL admission tested; WebView/GPU/device behavior is not exercised.");
    }
}
