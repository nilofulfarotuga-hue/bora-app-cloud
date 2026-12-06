import cv2,time,sys,numpy as np
src,dst=sys.argv[1],sys.argv[2]
t=time.time()
sr=cv2.dnn_superres.DnnSuperResImpl_create(); sr.readModel('EDSR_x3.pb'); sr.setModel('edsr',3)
cv2.setNumThreads(0)
im=cv2.imread(src); H,W=im.shape[:2]
out=np.zeros((H*3,W*3,3),np.uint8); T=250; P=10
for y in range(0,H,T):
  for x in range(0,W,T):
    y0,x0=max(0,y-P),max(0,x-P); y1,x1=min(H,y+T+P),min(W,x+T+P)
    o=sr.upsample(im[y0:y1,x0:x1])
    oy,ox=(y-y0)*3,(x-x0)*3; h=min(T,H-y)*3; w=min(T,W-x)*3
    out[y*3:y*3+h,x*3:x*3+w]=o[oy:oy+h,ox:ox+w]
  print(y, time.time()-t, flush=True)
cv2.imwrite(dst,out); print('done',out.shape, time.time()-t, flush=True)
