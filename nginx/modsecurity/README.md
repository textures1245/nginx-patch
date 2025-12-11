Nginx 1.27.5 Modsecurity3 Module Integration



ติดตัง lib ที่จำเป็นต่อการรัน module modsecurity3


sudo apt-get update
sudo apt-get install -y libmodsecurity3


cd /etc/nginx/modules/



2. ใน /etc/nginx/nginx.conf เพิ่มตัว load module ของ modesecurity3



nano /etc/nginx/nginx.conf

# เพิ่ม load_modules ด้านบนสุดของ file
load_module /etc/nginx/modules/ngx_http_modsecurity_module.so;



3. สร้าง folder สำหรับเก็บ config ที่ใช้ในการสร้าง rules สำหรับ Modsecurity3



sudo mkdir -p /etc/nginx/modsec



4. โหลดค่า default configs เพื่อป้องกันการถูก inject ตามมารตฐาน OWASP CRS Setup จาก modsecurity3 และ OWASP CRS


sudo wget https://raw.githubusercontent.com/SpiderLabs/ModSecurity/v3/master/modsecurity.conf-recommended -O /etc/nginx/modsec/modsecurity.conf

# 2. Download the required mapping file (prevents errors)
sudo wget https://raw.githubusercontent.com/SpiderLabs/ModSecurity/v3/master/unicode.mapping -O /etc/nginx/modsec/unicode.mapping

sudo sed -i 's/SecRuleEngine DetectionOnly/SecRuleEngine On/' /etc/nginx/modsec/modsecurity.conf

# Clone the rules into your config directory
sudo git clone https://github.com/coreruleset/coreruleset /etc/nginx/modsec/coreruleset

# Copy the example setup file to a production file
sudo cp /etc/nginx/modsec/coreruleset/crs-setup.conf.example /etc/nginx/modsec/coreruleset/crs-setup.conf

sudo bash -c 'cat > /etc/nginx/modsec/main.conf <<EOF
# 1. Include the Base Configuration
Include /etc/nginx/modsec/modsecurity.conf

# 2. Include the OWASP CRS Setup
Include /etc/nginx/modsec/coreruleset/crs-setup.conf

# 3. Include the OWASP Rules
# This includes all rules in the directory
Include /etc/nginx/modsec/coreruleset/rules/*.conf
EOF'

# เปิดการใช้งาน UTF-8 
sudo tee -a /etc/nginx/modsec/coreruleset/crs-setup.conf > /dev/null <<'EOF'
SecAction \
 "id:900220,\
 phase:1,\
 pass,\
 t:none,\
 nolog,\
 tag:'OWASP_CRS',\
 ver:'OWASP_CRS/4.21.0-dev',\
 setvar:'tx.allowed_request_content_type=|application/x-www-form-urlencoded| |multipart/form-data| |text/xml| |application/xml| |application/soap+xml| |application/json| |application/reports+json| |application/csp-report|',\
 setvar:tx.crs_validate_utf8_encoding=1"
EOF



5. เปิดการใช้งาน modesecurity3

5.1 ในกรณีที่ต้องการตั้งค่าโดยส่งผลทุก location ให้ set ใน /etc/nginx/nginx.conf ดังนี้



http {
    modsecurity on;
    modsecurity_rules_file /etc/nginx/modsec/main.conf;
     ....
}




5.1 ในกรณีที่ต้องการตั้งค่าให้ส่งผลเฉพาะ location นั้น ๆ ให้เข้าไปใน .conf ของไฟล์นั้นแล้วใส่




# สมมุติเป็น /etc/nginx/conf.d/default.conf

location / {
    modsecurity on;
    modsecurity_rules_file /etc/nginx/modsec/main.conf;
     ....
}




จากนั้น



nginx -t
nginx -s reload



ตัวอย่างการเทส SQL injection ผ่าน query parameter ของ API (ต้องเป็น 403 ทุกตัว)



curl --insecure -I "https://localhost/api/v1/share_link/download_folder?language=th&folder_id=1%27%20AND%205656%3DCAST%28%28CHR%28113%29%7C%7CCHR%28113%29%7C%7CCHR%28112%29%7C%7CCHR%28112%29%7C%7CCHR%28113%29%29%7C%7C%28SELECT%20COALESCE%28CAST%28status_lock_file%20AS%20VARCHAR%2810000%29%29%3A%3Atext%2C%28CHR%2832%29%29%29%20FROM%20public.tbl_file_backup%20ORDER%20BY%20id%20OFFSET%206%20LIMIT%201%29%3A%3Atext%7C%7C%28CHR%28113%29%7C%7CCHR%28106%29%7C%7CCHR%2898%29%7C%7CCHR%2898%29%7C%7CCHR%28113%29%29%20AS%20NUMERIC%29--%20rvIX"


curl --insecure -I "https://localhost/api/v1/share_link/download_folder?language=th&folder_id=-1148%27%20UNION%20ALL%20SELECT%20NULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2C%28CHR%28113%29%7C%7CCHR%28113%29%7C%7CCHR%28112%29%7C%7CCHR%28112%29%7C%7CCHR%28113%29%29%7C%7C%28CHR%28113%29%7C%7CCHR%2869%29%7C%7CCHR%28114%29%7C%7CCHR%2878%29%7C%7CCHR%28114%29%7C%7CCHR%2872%29%7C%7CCHR%2874%29%7C%7CCHR%28103%29%7C%7CCHR%2881%29%7C%7CCHR%28116%29%29%7C%7C%28CHR%28113%29%7C%7CCHR%28106%29%7C%7CCHR%2898%29%7C%7CCHR%2898%29%7C%7CCHR%28113%29%29%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL%2CNULL--%20XuVS"

curl --insecure -I "https://localhost/api/v1/share_link/download_folder?language=th&folder_id=1%27%3BSELECT%20PG_SLEEP%285%29-"

curl --insecure -I "https://localhost/api/v1/share_link/download_folder?language=th&folder_id=1%60%29%20WHERE%208372%3D8372%20AND%209780%3D%28SELECT%20%28CASE%20WHEN%20%289780%3D8688%29%20THEN%209780%20ELSE%20%28SELECT%208688%20UNION%20SELECT%209304%29%20END%29%29--%20mHSZ"


curl --insecure -I "https://localhost/api/v1/share_link/download_folder?language=th&folder_id=1%29%29%20AND%201105%3D%28SELECT%20%28CASE%20WHEN%20%281105%3D9429%29%20THEN%201105%20ELSE%20%28SELECT%209429%20UNION%20SELECT%206851%29%20END%29%29--%20ncNA"

curl --insecure -I "https://localhost/api/v1/share_link/download_folder?language=th&folder_id=1%27%7C%7C%28SELECT%20%28CHR%2867%29%7C%7CCHR%28114%29%7C%7CCHR%2898%29%7C%7CCHR%28106%29%29%20WHERE%209883%3D9883%20AND%207524%3D5918%29%7C%7C%27"

curl --insecure -I "https://localhost/api/v1/share_link/download_folder?language=th%27%20IN%20BOOLEAN%20MODE%29%20AND%201329%3D%28SELECT%20%28CASE%20WHEN%20%281329%3D6299%29%20THEN%201329%20ELSE%20%28SELECT%206299%20UNION%20SELECT%208688%29%20END%29%29--%20gmkp&folder_id=1"









Rules ทั้งหมดจาก OWASP CRS ของ v.4x


root@vm-playground-2:/usr/local/src/nginx# ls /etc/nginx/modsec/coreruleset/rules/ | grep REQUEST
REQUEST-900-EXCLUSION-RULES-BEFORE-CRS.conf.example
REQUEST-901-INITIALIZATION.conf
REQUEST-905-COMMON-EXCEPTIONS.conf
REQUEST-911-METHOD-ENFORCEMENT.conf
REQUEST-913-SCANNER-DETECTION.conf
REQUEST-920-PROTOCOL-ENFORCEMENT.conf
REQUEST-921-PROTOCOL-ATTACK.conf
REQUEST-922-MULTIPART-ATTACK.conf
REQUEST-930-APPLICATION-ATTACK-LFI.conf
REQUEST-931-APPLICATION-ATTACK-RFI.conf
REQUEST-932-APPLICATION-ATTACK-RCE.conf
REQUEST-933-APPLICATION-ATTACK-PHP.conf
REQUEST-934-APPLICATION-ATTACK-GENERIC.conf
REQUEST-941-APPLICATION-ATTACK-XSS.conf
REQUEST-942-APPLICATION-ATTACK-SQLI.conf
REQUEST-943-APPLICATION-ATTACK-SESSION-FIXATION.conf
REQUEST-944-APPLICATION-ATTACK-JAVA.conf
REQUEST-949-BLOCKING-EVALUATION.conf



