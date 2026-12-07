import re,sys
def strip(s):
    s=re.sub(r"//[^\n]*","",s)
    s=re.sub(r"r?'''.*?'''|r?\"\"\".*?\"\"\"","''",s,flags=re.S)
    s=re.sub(r"'(?:\\.|[^'\\\n])*'|\"(?:\\.|[^\"\\\n])*\"","''",s)
    return s
for f in sys.argv[1:]:
    s=strip(open(f,encoding='utf-8').read())
    print(f, s.count('(')-s.count(')'), s.count('[')-s.count(']'), s.count('{')-s.count('}'))
