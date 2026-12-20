#pragma once
#include <binder/IInterface.h>
namespace android::os::casefoldingremover {
class ICasefoldingRemover : public IInterface {
  public:
    DECLARE_META_INTERFACE(CasefoldingRemover);
    virtual binder::Status removeCasefolding(const std::string&) { return binder::Status::ok(); }
};
}
