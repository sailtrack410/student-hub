package com.studenthub.integration.jw.query;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.studenthub.exception.BusinessException;
import com.studenthub.modules.jwauth.config.JwProperties;
import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.*;
import java.net.*;
import java.nio.charset.*;
import java.util.*;
import static org.junit.jupiter.api.Assertions.*;

class JwQueryTransportTest {
    HttpServer server;JwQueryTransport client;
    String response="[]",type="application/json;charset=UTF-8",location="";
    int status=200;volatile String captured,cookie; volatile boolean delayedBody;
    @BeforeEach void start() throws Exception {
        server=HttpServer.create(new InetSocketAddress("127.0.0.1",0),0);
        server.createContext("/",x->{
            captured=new String(x.getRequestBody().readAllBytes(),StandardCharsets.US_ASCII);
            cookie=x.getRequestHeaders().getFirst("Cookie");
            x.getResponseHeaders().set("Content-Type",type);
            if(!location.isEmpty())x.getResponseHeaders().set("Location",location);
            byte[] body=response.getBytes(type.contains("GBK")?JwQueryTransport.GBK:StandardCharsets.UTF_8);
            x.sendResponseHeaders(status,body.length);
            if(delayedBody) { x.getResponseBody().write(body,0,1);x.getResponseBody().flush();try { Thread.sleep(3000); } catch(InterruptedException e) { Thread.currentThread().interrupt(); } }
            try { x.getResponseBody().write(body); } finally { x.close(); }
        });server.start();
        var p=new JwProperties();p.setJwBaseUrl("http://127.0.0.1:"+server.getAddress().getPort());
        client=new JwQueryTransport(p,new ObjectMapper());
    }
    @AfterEach void stop(){server.stop(0);}
    @Test void dropdownAcceptsTextPlainJsonAndPreservesNestedFormParameters() {
        type="text/plain;charset=UTF-8";response="[{\"code\":\"20260\",\"name\":\"第一学期\"}]";
        var r=client.options("JSESSIONID=test","Ms_COMMON_FBXNXQ","xtdm=jw&zxtdm=7&kgmc=kw_fbksap");
        assertEquals("第一学期",r.get(0).name());assertEquals("JSESSIONID=test",cookie);
        assertTrue(captured.contains("paramValue=xtdm%3Djw%26zxtdm%3D7%26kgmc%3Dkw_fbksap"));
    }
    @Test void gbkChineseFormAndResponseAreNotCorrupted() {
        type="text/html;charset=GBK";response="<h1>考试安排表</h1>没有检索到记录";
        String r=client.post("fixture","/query",Map.of("title","开学补考"),JwQueryTransport.GBK);
        assertTrue(r.contains("考试安排表"));assertTrue(captured.contains("%BF%AA%D1%A7%B2%B9%BF%BC"));
    }
    @Test void upstream500DoesNotPretendSessionExpired() {
        status=500;var e=assertThrows(BusinessException.class,()->client.options("fixture","test",""));assertEquals("JW_502_01",e.getCode());
    }
    @Test void loginRedirectNeverForwardsSchoolCookies() {
        status=302;location="https://sso.mycc.edu.cn/mcauth/login";
        var e=assertThrows(BusinessException.class,()->client.options("fixture","test",""));assertEquals("JW_401_02",e.getCode());
    }
    @Test void htmlLoginWithHttp200IsExpired() {
        response="<html><input type=password name=password></html>";
        assertEquals("JW_401_02",assertThrows(BusinessException.class,()->client.options("fixture","test","")).getCode());
    }
    @Test void unknownAndDuplicateDictionaryStructuresAreRejected() {
        for(String body:new String[]{"{}","[{\"code\":\"1\"}]","[{\"code\":\"1\",\"name\":\"A\"},{\"code\":\"1\",\"name\":\"B\"}]"}) {
            response=body;assertEquals("JW_502_01",assertThrows(BusinessException.class,()->client.options("fixture","test","")).getCode());
        }
    }
    @Test void oversizedResponseIsRejected() {
        response="x".repeat(4*1024*1024+1);assertEquals("JW_502_01",assertThrows(BusinessException.class,()->client.options("fixture","test","")).getCode());
    }
    @Test void timeoutAlsoCoversResponseBodyAfterHeaders() {
        delayedBody=true;response="x".repeat(1024);
        var p=new JwProperties();p.setJwBaseUrl("http://127.0.0.1:"+server.getAddress().getPort());p.setReadTimeoutSeconds(1);
        client=new JwQueryTransport(p,new ObjectMapper());long start=System.nanoTime();
        assertEquals("JW_502_01",assertThrows(BusinessException.class,()->client.options("fixture","test","")).getCode());
        assertTrue(java.time.Duration.ofNanos(System.nanoTime()-start).toMillis()<2500);
    }
    @Test void unknownRedirectDoesNotInvalidateAccount() {
        status=302;location="/frame/errors/405.jsp";
        assertEquals("JW_502_01",assertThrows(BusinessException.class,()->client.options("fixture","test","")).getCode());
    }
}
