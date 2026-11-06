package com.studenthub.integration.pdm;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.studenthub.modules.pdm.PdmException;
import org.springframework.stereotype.Component;
import java.net.URI;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.util.Base64;

@Component
public class PdmLinkParser {
    private final ObjectMapper json;
    public PdmLinkParser(ObjectMapper json) { this.json = json; }

    /** Decode only to check format. Only getBaseInfo can establish the authenticated identity. */
    public String token(String link) {
        try {
            if (link == null || link.length() > 8192) throw PdmException.invalid();
            URI uri = URI.create(link.trim());
            if (!"https".equalsIgnoreCase(uri.getScheme()) || !"pdm.mycc.edu.cn".equalsIgnoreCase(uri.getHost())
                    || uri.getRawUserInfo() != null || (uri.getPort() != -1 && uri.getPort() != 443)
                    || !"/pdm/pdmui/student/mb/index.html".equals(uri.getRawPath()) || uri.getRawQuery() == null)
                throw PdmException.invalid();
            String token = null;
            for (String pair : uri.getRawQuery().split("&", -1)) {
                String[] p = pair.split("=", 2);
                if ("Authorization".equals(URLDecoder.decode(p[0], StandardCharsets.UTF_8))) {
                    if (token != null || p.length != 2) throw PdmException.invalid();
                    token = URLDecoder.decode(p[1], StandardCharsets.UTF_8);
                }
            }
            if (token == null || token.length() > 4096 || !token.matches("[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+"))
                throw PdmException.invalid();
            String[] parts = token.split("\\.");
            var header = json.readTree(Base64.getUrlDecoder().decode(parts[0]));
            var payload = json.readTree(Base64.getUrlDecoder().decode(parts[1]));
            if (!"HS256".equals(header.path("alg").asText()) || !payload.isObject()) throw PdmException.invalid();
            return token;
        } catch (PdmException e) { throw e; }
        catch (Exception e) { throw PdmException.invalid(); }
    }
}
