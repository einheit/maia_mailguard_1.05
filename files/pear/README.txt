The PEAR modules Maia's web interface uses
==========================================

PEAR is discontinued: since December 2026, pear.php.net is a static
archive, its package lists and its uncompressed downloads fail, and it is
to close after 2027. Maia's installers and its upgrade install the PEAR
modules with Composer (files/composer/README.txt). When Composer can not,
they install them from the files here instead, without the network
(pear_modules and pear_shipped, in each platform's scripts/installer-lib.sh),
with "pear install --offline"; Mail_mimeDecode then gets Maia's copy of it
fixed for PHP 8, from files/composer/mail-mimedecode.

Each file is the release as pear.php.net served it (pear.php.net/get/
NAME-VERSION.tgz), unchanged, downloaded on 2026-12-16 twice, along two
different routes, with the same SHA-256. The licence of each is named in
its package.xml, and its notices are in its files.

  File                          Licence          SHA-256
  Auth_SASL-1.2.0.tgz           BSD              6efa4c01031d8e04dfde91988f2694b3505c24337046725f590cc1a89a30d254
  Log-1.13.3.tgz                MIT License      9ca6fd7815c79b2ee3c40c2ad8cd8b41732f609b67f7a9db8efc8f7ae63201a4
  Mail-2.0.0.tgz                New BSD License  07002af5e62a81fc1e533887c17a81ed773b73d0234f82437f12c91f797dcffa
  Mail_Mime-1.10.12.tgz         BSD Style        da4add41ae3fa5e8444962f6d88690e5001ebd3000abfb792c85a0e418dc82d5
  Mail_mimeDecode-1.5.6.tgz     BSD Style        8323344fb2e3266339675adee6b373dcb9a41c730f34f4141ffe891f2c9818f7
  Math_BigInteger-1.0.3.tgz     MIT              ad0873c77fc2387e24984f4bad1c48b29442299aad9cdbeea1d2da23fbf796ef
  Net_IMAP-1.1.4.tgz            PHP License      1b590bdd6d8e8743b9d0e580d7d36e9e6e2769c3682ae17721d7e78199f90638
  Net_POP3-1.3.8.tgz            BSD              3b8fee2e559edf66ded401563df7251f3d78983ebbc114d0087a3112835e55fd
  Net_SMTP-1.12.2.tgz           BSD-2-Clause     1512ee9574be5229c13b4ac19a2b33cf0d15acd84f0e31aad43ebfda23f0b48f
  Net_Socket-1.2.2.tgz          BSD-2-Clause     1f971cf0f80fa6a7bbbebb8695917293eaede976680718413847177633a41689
  Numbers_Roman-1.0.2.tgz       PHP              eabea8c3720b5ad849dce9682b4c183696d72325302f9917c59711cc75d1873e
  Numbers_Words-0.18.2.tgz      PHP              87938e90ec8c7caf0e0591fa2f4fd56dfbc814fda68863a0aaf7ca529ee5991a
  Pager-2.5.1.tgz               BSD              f4543a5a99baf76592127e6f5ee9f6fa0a45abf6275dab8de1968bc8dcb46461

To check them:

  cd files/pear && sha256sum -c SHA256SUMS
