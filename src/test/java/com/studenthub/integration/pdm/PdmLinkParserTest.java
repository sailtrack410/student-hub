package com.studenthub.integration.pdm;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.studenthub.modules.pdm.PdmException;
import org.junit.jupiter.api.Test;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.util.Base64;
import static org.junit.jupiter.api.Assertions.*;

class PdmLinkParserTest {
    final PdmLinkParser parser=new PdmLinkParser(new ObjectMapper());
    final String token=Base64.getUrlEncoder().withoutPadding().encodeToString("{\"alg\":\"HS256\"}".getBytes(StandardCharsets.UTF_8))+".e30.signature";
    String url(String t){return "https://pdm.mycc.edu.cn/pdm/pdmui/student/mb/index.html?Authorization="+t+"#/home";}
    @Test void acceptsUrlAndPercentEncoding(){assertEquals(token,parser.token(url(token)));assertEquals(token,parser.token(url(URLEncoder.encode(token,StandardCharsets.UTF_8))));}
    @Test void rejectsWrongOriginSchemePathDuplicateParametersAndHeaderInjection(){
        for(String input:new String[]{null,"",token,url(token).replace("https:","http:"),url(token).replace("pdm.mycc.edu.cn","pdm.mycc.edu.cn.evil.test"),url(token).replace("pdm.mycc.edu.cn","pdm.mycc.edu.cn@evil.test"),url(token).replace("/student/mb/","/teacher/pc/"),url(token).replace("#/home","&Authorization="+token),url(token)+" ",url("none.e30.signature"),url(token+"%0D%0AX-Test:bad")}) {
            if(input!=null&&input.equals(url(token)+" ")){assertEquals(token,parser.token(input));continue;}
            assertThrows(PdmException.class,()->parser.token(input));
        }
    }
}
