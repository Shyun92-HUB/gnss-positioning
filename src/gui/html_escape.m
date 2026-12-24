function s = html_escape(s)
% HTML_ESCAPE  사용자가 넣은 글자를 HTML 로 해석되지 않게 바꾼다
s = strrep(strrep(strrep(strrep(char(s), '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), '"', '&quot;');
end
