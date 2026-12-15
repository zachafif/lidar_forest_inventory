# -*- coding: utf-8 -*-
"""
The script performs ETL (Extract, Transform, Load) operations for lasmetric extraction from SFTP,
processes the data using R scripts, and updates a SQL database with the extracted information.
    
:param age: The `age` parameter in the script represents the age of the petak (forest stand) being
processed. It is calculated based on certain conditions related to the age of the petak. The age is
used in the file naming and directory structure for organizing the output of the lasmetric
extraction process
:param file: The `file` parameter in the script refers to the name of the file being processed
within the loop. It is used to identify and work with individual files within the specified
directories during the ETL (Extract, Transform, Load) process
:param folder: The `folder` parameter in the script refers to the current folder being processed
within the loop. It is a variable that holds the name of the folder being iterated over in the SFTP
directory. This variable is used to navigate through different folders and perform operations on the
files within each folder
:param folder_sp: The `folder_sp` parameter in the script refers to the local directory path where
the output files will be stored after processing. It is constructed based on the species, age, and
region code
:param output_sftp_stratum: The `output_sftp_stratum` parameter in the script refers to the output
directory path on the SFTP server where the processed files will be stored. It is constructed based
on the species, age, and region information for each file being processed
:param csv_source: The `csv_source` parameter in the script refers to the local path of the CSV file
that is generated during the Lasmetric extraction process. This file contains the extracted metrics
data for a specific file
:param csv_dest: The `csv_dest` parameter in the script refers to the destination path on the SFTP
server where the extracted CSV file will be uploaded after the lasmetric extraction process is
completed. It is used to specify the location where the output CSV file will be stored on the SFTP
server
:param file_path_loc: The `file_path_loc` parameter in the script refers to the local file path
where the downloaded file from the SFTP server will be saved or is already saved. This path is used
for processing the file locally before potentially uploading it back to the SFTP server or
performing other operations on it within the
:param file_path_sftp: The `file_path_sftp` parameter in the script refers to the full path of the
file on the SFTP server that needs to be downloaded for processing. It is used to identify the
location of the file on the SFTP server before downloading it locally for further operations
"""
"""
Created on Wed Apr 17 11:11:39 2024

@author: 00028263
"""

# ETL Script for lasmetric Extraction.
# Version: 08.7
# Authors: Zachary Afif
# Created: 12/10/2023
# Last Modified: 21/01/2026

import paramiko
import os
import pyodbc
import rpy2.robjects as robjects
from datetime import datetime, timedelta
import rpy2.robjects.packages as rpackages
from rpy2.robjects.packages import importr
import pandas as pd
from subprocess import call

'''
utils = rpackages.importr('utils')
utils.chooseCRANmirror(ind=1)
utils.install_packages('lidR')
utils.install_packages('"sf", "lidRmetrics"')
utils.install_packages('"raster","rgdal","rgeos","reshape2","sp", "terra","Lmoments"')
utils.install_packages('tools')
'''

# import R's "base" package
base = importr('base')
lidr=importr('lidR')
sf=importr('sf')
lidrmetrics=importr('lidRmetrics')
raster=importr('raster')
reshape=importr('reshape2')
sp=importr('sp')
terra=importr('terra')
tools=importr('tools')
Lmoments=importr('Lmoments') 

# connect paramiko to SFTP 93
VAR_SFTP_USER = "Lcca"
VAR_SFTP_HOST = "172.30.178.94"
VAR_SFTP_PORT = 8022 
VAR_SFTP_PASS = "!mbV0WUW"

ssh = paramiko.SSHClient()
ssh.set_missing_host_key_policy(paramiko.AutoAddPolicy())
ssh.connect(hostname=VAR_SFTP_HOST,
            username=VAR_SFTP_USER,
            password=VAR_SFTP_PASS,
            port=VAR_SFTP_PORT)


#Connect to db
con = pyodbc.connect(
'DRIVER={SQL Server};'
'SERVER=10.30.160.48;'
'DATABASE=fmis_app;'
'UID=LiDAR;'
'PWD=LiDAR;'
)
        
cursor = con.cursor()


# create an SFTP client object
parent_dir="/Lcca/Digital_Forest_Inventory/01 Data Acquisition" #Input folder SFTP
sftp = ssh.open_sftp()
vendor_dir = sftp.listdir(parent_dir)
output_dir="/Lcca/Digital_Forest_Inventory/02 Lidarmetric/" #Output Folder SFTP

'''
# Unmark for testing
parent_dir="/Lcca/Digital_Forest_Inventory/05 Other/tes_etl/input" #Input folder SFTP
sftp = ssh.open_sftp()
vendor_dir = sftp.listdir(parent_dir)
output_dir="/Lcca/Digital_Forest_Inventory/05 Other/tes_etl/output/" #Output Folder SFTP
'''

#Path for Output file in local
local_dir="D:/Apps/DFI/data" #Output Folder Local
#local_dir="C:/Users/00028263/Documents/04.Etc/ETL/tes" #Output Folder Local
current_date=(datetime.now() + timedelta(days=-1))

def lasmetric_ext(age, file, folder,folder_sp,output_sftp_stratum,csv_source,csv_dest,file_path_loc,file_path_sftp):

    if (os.path.isfile(file_path_loc)==True):
        os.remove(file_path_loc)
        sftp.get(file_path_sftp, file_path_loc)
    else:
        sftp.get(file_path_sftp, file_path_loc)
    
    # Load the R script
    with open("D:/Apps/DFI/script/lasmetricextraction3_server_test.R", "r") as r_script:
        r_code = r_script.read()
    # Specify the command-line arguments
    if (os.path.exists(folder_sp)):
        pass
    else:
        os.mkdir(folder_sp)
        
    folder_petak=folder_sp+"/"+name+"/"
    output_folder = folder_petak    
    
    if (os.path.exists(folder_petak)):
        pass
    else:
        os.mkdir(folder_petak)

    # Assign the string vector to an R variable
    robjects.r.assign("input_r", file_path_loc)
    robjects.r.assign("output_r", output_folder)
    robjects.r.assign("name_r", name)
            
    # Execute the modified R code using rpy2
    robjects.r(r_code)

    #Push lasmetric to SFTP
    try:
        folder_petak_sftp=output_sftp_stratum+"/"+name+"/"
        sftp.chdir(output_sftp_stratum)  # Test if remote_path exists
        try:
            sftp.mkdir(folder_petak_sftp)
        except:
            pass
    except:
        folder_petak_sftp=output_sftp_stratum+"/"+name+"/"
        sftp.mkdir(output_sftp_stratum) # Create remote path if doesn't exist
        sftp.mkdir(folder_petak_sftp)
      
    #Push lasmetric to SFTP
    sftp.put(csv_source,csv_dest)
    
    #Check if CSV already generated
    loc_size=os.stat(csv_source).st_size
    sftp_size=sftp.stat(csv_dest).st_size
    if sftp_size==loc_size:
        os.remove(file_path_loc)  
    else:
        print(f"File {file} has Successfully Extracted and Laz file is deleted...")
    
    
   
for vendor in vendor_dir: #Loop through folder by unit
    vendor_path=parent_dir+"/"+vendor+"/02 Normalized"
    input_folder = sftp.listdir(vendor_path)
    for folder in input_folder: #Loop through folder in normalized directory
        print(f"Opening folder {folder} ...")
        folder_path=vendor_path+"/"+folder
        input_file = sftp.listdir(folder_path)
        output_sftp = output_dir+folder
        utime = sftp.stat(folder_path).st_mtime
        last_modified = datetime.fromtimestamp(utime) #Get last modified timestamp
        print(f"Folder last modified on {last_modified}")
        print(f"Current date is {current_date}")
        if (current_date<=last_modified): #Loop through only folder last modified yesterday
            for file in input_file:
                start=datetime.now()
                starttime=datetime.now().strftime("%Y-%m-%d %H:%M:%S") #record process start time
                print(f"Start process {file}...time start: {starttime}")
                
                #Declare Variables
                splitted=os.path.splitext(file)[0] 
                info=splitted.split("_") #Parse filename
                stdregid=info[2] #Get Standreg ID
                #species=info[1] #Get species
                uf_acqdate=info[0] #Get acquisition date

                # Open table as dataframe
                print("Open connection to SQL table...")
                sql="SELECT *, replace(concat(standregid,'_',acqdate),'-','') as stdregdate FROM [FMIS_APP].[dbo].[GY_LiDARlog]"
                df = pd.read_sql(sql, con)
                sql2="SELECT * FROM [SMFFMIS].[dbo].[PQ_Lidarplan]"
                df2 = pd.read_sql(sql2, con)     
                sql3=f"Select Region, a.Age, b.SpeciesCode FROM [SMFFMIS].[dbo].SR_standreg a Join [SMFFMIS].[dbo].[vw_LidarAssessment] b on a.StandRegID=b.StandRegID Where b.StandRegID={stdregid}"
                df3 = pd.read_sql(sql3, con)
                print("connection to SQL table success...")
                
                #More Variables
                species=df3.SpeciesCode[0] #Identify Species
                if species=="EHIB" or species=="EMIX" :
                   species="EPEL"
                elif species=="AHIB" or species=="AMIX":
                   species="ACRA"
                else:
                    pass
                print(f"Species: {species}")
                region=df3.Region[0] #Identify Region
                if region=="RIAU":
                   regionco="RI"
                elif region=="JAMBI":
                   regionco="JB"
                else:
                   regionco="PB"
                print(f"Region: {region}")
                    
                actual_age=df3.Age[0] #Identify Age
                if actual_age<=2.5 and region=="RIAU":
                   age=24
                else:
                   age=36 #Change to 24 if the models are ready
                print(f"Petak age: {age}")
                    
                #Path list      
                name=stdregid
                file_path_sftp=folder_path+"/"+file
                file_path_loc=local_dir+"/"+folder+"/"+file
                folder_sp=local_dir+"/"+folder+"/"+species+"_"+str(age)+"_"+regionco+"/"
                output_sftp_stratum= output_sftp+"/"+species+"_"+str(age)+"_"+regionco+"/"
                csv_source=folder_sp+"/"+name+"/"+name+"_metric.csv"
                csv_dest=output_sftp_stratum+name+"/"+name+"_metric.csv"
                pass_code=0
                processstatus=0
                stdregdate=stdregid+"_"+uf_acqdate
                

                #Run Lasmetric Extraction
                print(f"File {file} Starting extraction process...")
                if  (stdregdate in df['stdregdate'].values): #Check if there is any match record in table
                    df_filter=df.loc[df['stdregdate'] == stdregdate]['processstatus']
                    if (df_filter.any()==0): #Process the metric if process status is 0
                        if(os.path.exists(local_dir+"/"+folder)):
                            try:
                                lasmetric_ext(age, file, folder,folder_sp,output_sftp_stratum,csv_source,csv_dest,file_path_loc,file_path_sftp)
                                processstatus += 1
                                print(f"File {file} successfully extracted!")

                            except:
                                processstatus = 0
                                print(f"File {file} process failed!")
                        else:
                            os.mkdir(local_dir+"/"+folder) #create directory if not exist
                            try:
                                lasmetric_ext(age, file, folder,folder_sp,output_sftp_stratum,csv_source,csv_dest,file_path_loc,file_path_sftp)
                                processstatus += 1
                                print(f"File {file} successfully extracted!")
                            except:
                                processstatus = 0
                                print(f"File {file} process failed!")
                    else: #processstatus is 1
                        file_exist=os.path.isfile(file_path_loc)
                        if file_exist==True:
                            print(f"File {file} already exist in local!")
                            loc_size=os.stat(file_path_loc).st_size
                            sftp_size=sftp.stat(file_path_sftp).st_size
                            if sftp_size>loc_size:
                                print(f"Overwrite File {file}...")
                                os.remove(file_path_loc)
                                sftp.remove(csv_dest)
                                lasmetric_ext(age, file, folder,folder_sp,output_sftp_stratum,csv_source,csv_dest,file_path_loc,file_path_sftp)
                                processstatus += 1
                                print(f"File {file} successfully extracted!")
                        else:
                            print(f"File {file} has been processed!")
                            pass_code+=1
                else: #No match in table (default condition)
                    try:
                        sftp.chdir(output_sftp)  # Test if remote_path exists
                    except:
                        sftp.mkdir(output_sftp)  # Create remote path if doesn't exist
                    if(os.path.exists(local_dir+"/"+folder)):
                        try:
                            lasmetric_ext(age, file, folder,folder_sp,output_sftp_stratum,csv_source,csv_dest,file_path_loc,file_path_sftp)
                            processstatus += 1
                            print(f"File {file} successfully extracted!")
                        except:
                            processstatus = 0
                            print(f"File {file} process failed!")
                    else:
                        os.mkdir(local_dir+"/"+folder) #create directory if not exist
                        try:
                            lasmetric_ext(age, file, folder,folder_sp,output_sftp_stratum,csv_source,csv_dest,file_path_loc,file_path_sftp)
                            processstatus += 1
                            print(f"File {file} successfully extracted!")
                        except:
                            processstatus = 0
                            print(f"File {file} process failed!")
            

                #Prepare variable input to DB
                infilename = csv_source
                infolder = folder_sp+"/"+name+"/"
                processname = 'Lasmetric' 
                outfilename = csv_dest 
                outfolder = output_sftp_stratum+name+"/"
                standregid = int(stdregid)
                endtime = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
                acqdate=f"{uf_acqdate[:4]}-{uf_acqdate[4:6]}-{uf_acqdate[6:8]}"

                #Assessment Window Check
                
                try:
                    act=df2.loc[df2['StandRegID']==int(standregid)]
                except:
                    act=df3
                    act['Inactive']=0

                #if act.Inactive.bool()==True: #If petak marked inactive then dont write to DB
                #    print("Petak outside assessment window or  already processed.")
                #    if (act.MOD_Date>datetime.strptime(str(acqdate), "%Y-%m-%d")).values and (act.AssessmentReason.values.astype(str)[0]=='Sudah Tebang'):
                #        print("Petak already harvested")
                #        pass_code=0 
                #    else:
                #        pass_code+=1       
                #else:
                #    print("Petak is within assessment window.")
                #    pass_code=0
                
                pass_code=0
                
                # Execute query Inject to SQL
                if (pass_code==0) and (processstatus>=1):
                    query_insert = f"INSERT INTO [FMIS_APP].[dbo].[GY_LiDARLog] (starttime,endtime,processname,infilename,infolder,outfilename ,outfolder,standregid,acqdate,processstatus) VALUES ('{starttime}','{endtime}','{processname}','{infilename}','{infolder}','{outfilename}' ,'{outfolder}',{standregid},'{acqdate}',{processstatus});"
                    cursor.execute(query_insert)
                    con.commit()
                    query_insert2 = f"UPDATE [SMFFMIS].[dbo].[PQ_Lidarplan] SET AssessmentActDate='{acqdate}',AssessmentStatus='Done',AssessmentReason='MRI',Inactive=1,MOD_Date='{endtime}' WHERE StandRegID={standregid}"
                    cursor.execute(query_insert2)
                    con.commit()
                    print("Injection to DB is successful !")
                    
                else: 
                    print("Not injected to DB!")
                    pass

                end=datetime.now()
                proctime=end-start
                proctime_minute=proctime.seconds/60
                
                # Remove the specified  
                # file path 
                #try: 
                #    os.remove(file_path_loc)
                #    print(f"File {file} Deleted!")
                #except OSError as error: 
                #    print(error) 
                #    print("File path can not be removed")   

                print(f"File {file} successfully processed!, time taken {proctime_minute} minutes")
 
#close connection to db
con.close()
sftp.close()
print ("processing for batch "+str(current_date)+" is done!")         
